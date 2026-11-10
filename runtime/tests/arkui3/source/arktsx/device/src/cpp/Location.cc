/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "device-interop.h"

#include <chrono>
#include <thread>

#if defined(KOALA_ANDROID)
#include "android/DeviceJni.h"
#endif

// ---- Helpers ----

static KStringPtr makeString(const std::string& str) {
    return KStringPtr(str.c_str(), str.length(), true);
}

// A single position fix, shared by every platform backend.
struct LocationFix {
    double latitude{0.0};
    double longitude{0.0};
    double altitude{NAN};
    double accuracy{NAN};
    double speed{NAN};
    double direction{NAN};
    int64_t timeForFix{0};
    int32_t sourceType{0}; // 0 unknown, 1 GNSS, 2 network, 3 indoor, 4 RTK
};

struct LocationState {
    std::mutex mutex;
    LocationFix last;
    // Bumped by native backends on every fix; waitForLocation() resolves
    // while currentVersion > deliveredVersion and latches the value.
    uint64_t currentVersion{0};
    uint64_t deliveredVersion{0};
    std::atomic<bool> updating{false};
    int lastError{DEVICE_OK};
    std::string lastErrorText;

    // Resolved from backend threads; created on the VM thread.
    std::atomic<KVMDeferred*> waitDeferred{nullptr};

    void setError(int code, const std::string& text) {
        lastError = code;
        lastErrorText = text;
    }

#if defined(KOALA_OHOS) && HAS_OHOS_LOCATION
    Location_RequestConfig* requestConfig{nullptr};
#endif
#if defined(KOALA_LINUX) || defined(KOALA_MACOS) || defined(KOALA_WINDOWS)
    // Simulated backend: deterministic great-circle track.
    std::thread simThread;
    std::atomic<bool> simRunning{false};
    int intervalSec{1};
    uint64_t fixIndex{0};
#endif
};

// Deliver a fix from any thread: store, then wake the managed waiter.
// A woken waiter has consumed this fix, so latch the version here — the
// fast path in impl_Location_WaitForLocation must not re-serve it to the
// next waiter as "fresh".
static void deliverFix(LocationState* s, const LocationFix& fix) {
    KVMDeferred* toResolve = nullptr;
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        s->last = fix;
        s->currentVersion++;
        toResolve = s->waitDeferred.exchange(nullptr);
        if (toResolve) s->deliveredVersion = s->currentVersion;
    }
    if (toResolve) toResolve->resolve(toResolve, nullptr, 0);
}

// Wake pending waiters without rejecting: the interop ANI reject path
// passes a null ani_error and fatals, so dead streams resolve their
// waiters and the managed facade re-checks isUpdating() after waking
// (waitForFix() throws "stopped" there). `reason` is kept for diagnostics.
static void wakeWaiters(LocationState* s, const char* reason) {
    KVMDeferred* toWake = s->waitDeferred.exchange(nullptr);
    if (toWake) toWake->resolve(toWake, nullptr, 0);
    (void)reason;
}

// Teardown barrier between OS callbacks and the GC finalizer. The platform
// callbacks reach the state through a raw pointer (OHOS userData /
// g_activeLocation), so a per-instance "tearing down" flag cannot close the
// race — a callback that already holds the pointer would read the flag from
// freed memory. Every callback and deleteLocation() instead serialize on this
// process-wide mutex (static storage: it outlives every state, so it is never
// freed under a waiter) and re-validate the receiver against the backend's
// live pointer under it. Instance-scoped is impossible because the OS hands
// the callback only the opaque pointer with no room for a handle table.
// Callbacks arrive on the OS location thread at ~1 Hz; the mutex cost is
// negligible. Deadlock safety: nobody acquires this mutex while holding
// LocationState::mutex (deliverFix takes only the state mutex).
static std::mutex g_locationTeardownMutex;

// ---------------------------------------------------------------------------
// OHOS backend — liblocation_ndk.so
// ---------------------------------------------------------------------------

#if defined(KOALA_OHOS) && HAS_OHOS_LOCATION

// The state the OHOS stream currently delivers to; cleared by the finalizer
// under g_locationTeardownMutex before the state is freed (see the barrier
// comment above wakeWaiters).
static std::atomic<LocationState*> g_liveOhosLocation{nullptr};

static void onOhosLocationFix(Location_Info* location, void* userData) {
    auto* s = reinterpret_cast<LocationState*>(userData);
    if (!location || !s) return;
    // Teardown barrier: re-validate under the lock — once deleteLocation has
    // cleared g_liveOhosLocation, no callback may touch the freed state, not
    // even to read a flag from it.
    std::lock_guard<std::mutex> guard(g_locationTeardownMutex);
    if (g_liveOhosLocation.load() != s) return;
    Location_BasicInfo basic = OH_LocationInfo_GetBasicInfo(location);
    LocationFix fix;
    fix.latitude = basic.latitude;
    fix.longitude = basic.longitude;
    fix.altitude = basic.altitude;
    fix.accuracy = basic.accuracy;
    fix.speed = basic.speed;
    fix.direction = basic.direction;
    fix.timeForFix = basic.timeForFix;
    fix.sourceType = basic.locationSourceType;
    deliverFix(s, fix);
}

static int mapOhosLocationResult(Location_ResultCode rc, LocationState* s) {
    switch (rc) {
        case LOCATION_SUCCESS: return DEVICE_OK;
        case LOCATION_PERMISSION_DENIED:
            s->setError(DEVICE_ERROR_PERMISSION_DENIED,
                        "location permission denied (OHOS code 201)");
            return DEVICE_ERROR_PERMISSION_DENIED;
        case LOCATION_INVALID_PARAM:
            s->setError(DEVICE_ERROR_INVALID_PARAM,
                        "invalid location request parameter (OHOS code 401)");
            return DEVICE_ERROR_INVALID_PARAM;
        case LOCATION_NOT_SUPPORTED:
            s->setError(DEVICE_ERROR_UNSUPPORTED,
                        "location capability not supported (OHOS code 801)");
            return DEVICE_ERROR_UNSUPPORTED;
        case LOCATION_SWITCH_OFF:
            s->setError(DEVICE_ERROR_DISABLED,
                        "location switch is off (OHOS code 3301100)");
            return DEVICE_ERROR_DISABLED;
        case LOCATION_SERVICE_UNAVAILABLE:
            s->setError(DEVICE_ERROR_SERVICE_UNAVAILABLE,
                        "location service unavailable (OHOS code 3301000)");
            return DEVICE_ERROR_SERVICE_UNAVAILABLE;
        default:
            s->setError(DEVICE_ERROR_PLATFORM,
                        "OHOS location error code " + std::to_string((int)rc));
            return DEVICE_ERROR_PLATFORM;
    }
}

static Location_UseScene ohosUseScene(int useScene) {
    switch (useScene) {
        case 1: return LOCATION_USE_SCENE_NAVIGATION;
        case 2: return LOCATION_USE_SCENE_SPORT;
        case 3: return LOCATION_USE_SCENE_TRANSPORT;
        default: return LOCATION_USE_SCENE_DAILY_LIFE_SERVICE;
    }
}

#endif // KOALA_OHOS && HAS_OHOS_LOCATION

// ---------------------------------------------------------------------------
// Desktop backend — simulated deterministic track (qa fixture / dev loop)
// ---------------------------------------------------------------------------

#if defined(KOALA_LINUX) || defined(KOALA_MACOS) || defined(KOALA_WINDOWS)

// -std=c++17 sets __STRICT_ANSI__, which hides M_PI in MinGW's math.h.
#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

static double deg2rad(double d) { return d * M_PI / 180.0; }
static double rad2deg(double r) { return r * 180.0 / M_PI; }

// Great-circle interpolation between two WGS84 points. f in [0, 1].
static void interpolateTrack(double f, double lat1, double lon1,
                             double lat2, double lon2,
                             double& lat, double& lon) {
    double p1lat = deg2rad(lat1), p1lon = deg2rad(lon1);
    double p2lat = deg2rad(lat2), p2lon = deg2rad(lon2);
    double d = 2.0 * asin(sqrt(pow(sin((p2lat - p1lat) / 2.0), 2.0) +
                               cos(p1lat) * cos(p2lat) * pow(sin((p2lon - p1lon) / 2.0), 2.0)));
    if (d < 1e-12) { lat = lat1; lon = lon1; return; }
    double a = sin((1.0 - f) * d) / sin(d);
    double b = sin(f * d) / sin(d);
    double x = a * cos(p1lat) * cos(p1lon) + b * cos(p2lat) * cos(p2lon);
    double y = a * cos(p1lat) * sin(p1lon) + b * cos(p2lat) * sin(p2lon);
    double z = a * sin(p1lat) + b * sin(p2lat);
    lat = rad2deg(atan2(z, sqrt(x * x + y * y)));
    lon = rad2deg(atan2(y, x));
}

// Initial bearing (degrees clockwise from north) from point 1 towards point 2.
static double initialBearing(double lat1, double lon1, double lat2, double lon2) {
    double p1lat = deg2rad(lat1), p1lon = deg2rad(lon1);
    double p2lat = deg2rad(lat2), p2lon = deg2rad(lon2);
    double y = sin(p2lon - p1lon) * cos(p2lat);
    double x = cos(p1lat) * sin(p2lat) - sin(p1lat) * cos(p2lat) * cos(p2lon - p1lon);
    double deg = rad2deg(atan2(y, x));
    return fmod(deg + 360.0, 360.0);
}

// Moscow -> St. Petersburg, ~728 km, deterministic per fix index.
static const double kSimLat1 = 55.7558, kSimLon1 = 37.6173;
static const double kSimLat2 = 59.9311, kSimLon2 = 30.3609;
static const double kSimTrackMeters = 728000.0;
static const double kSimSpeedMps = 60.0 * 1000.0 / 3600.0; // 60 km/h

static void simThreadLoop(LocationState* s) {
    while (s->simRunning.load()) {
        const uint64_t n = ++s->fixIndex;
        double fraction = fmin(1.0, (double)n * (double)s->intervalSec * kSimSpeedMps / kSimTrackMeters);
        double lat, lon;
        interpolateTrack(fraction, kSimLat1, kSimLon1, kSimLat2, kSimLon2, lat, lon);
        LocationFix fix;
        fix.latitude = lat;
        fix.longitude = lon;
        fix.altitude = 156.0 + fraction * (4.0 - 156.0); // m, interpolated
        fix.accuracy = 8.0;                              // m
        fix.speed = kSimSpeedMps;                        // m/s
        fix.direction = initialBearing(lat, lon, kSimLat2, kSimLon2);
        fix.timeForFix = (int64_t)std::chrono::duration_cast<std::chrono::milliseconds>(
            std::chrono::system_clock::now().time_since_epoch()).count();
        fix.sourceType = 0; // unknown — synthetic source
        deliverFix(s, fix);
        // Sleep in small slices so stop() joins quickly.
        for (int slept = 0; slept < s->intervalSec * 4 && s->simRunning.load(); slept++) {
            std::this_thread::sleep_for(std::chrono::milliseconds(250));
        }
    }
}

static int linuxSimStart(LocationState* s, int intervalSec) {
    if (s->simRunning.load()) return DEVICE_OK;
    s->intervalSec = intervalSec;
    s->fixIndex = 0;
    s->simRunning.store(true);
    s->simThread = std::thread(simThreadLoop, s);
    return DEVICE_OK;
}

static void linuxSimStop(LocationState* s) {
    if (!s->simRunning.exchange(false)) return;
    if (s->simThread.joinable()) s->simThread.join();
}

#endif // KOALA_LINUX || KOALA_MACOS || KOALA_WINDOWS

// ---------------------------------------------------------------------------
// Android backend routing — DeviceBridge delivers on the main looper thread
// to the instance that started the update stream (one active stream per
// process, matching the single LocationManager the bridge owns).
// ---------------------------------------------------------------------------

#if defined(KOALA_ANDROID)

static std::atomic<LocationState*> g_activeLocation{nullptr};

static void onAndroidFix(double latitude, double longitude, double altitude,
                         double accuracy, double speed, double direction, int64_t timeForFix) {
    LocationState* s = g_activeLocation.load();
    if (!s) return;
    // Teardown barrier (see g_locationTeardownMutex): re-validate under the
    // lock — the finalizer clears g_activeLocation before freeing the state,
    // so a callback that loaded the pointer just before must bail here
    // instead of dereferencing freed memory.
    std::lock_guard<std::mutex> guard(g_locationTeardownMutex);
    if (g_activeLocation.load() != s) return;
    LocationFix fix;
    fix.latitude = latitude;
    fix.longitude = longitude;
    fix.altitude = altitude;
    fix.accuracy = accuracy;
    fix.speed = speed;
    fix.direction = direction;
    fix.timeForFix = timeForFix;
    fix.sourceType = 1; // GNSS/network indistinguishable here; report GNSS
    deliverFix(s, fix);
}

// Returns true when `s` was the active receiver: only then may the Kotlin
// stream be stopped. A stale instance being finalized must not tear down the
// stream of a newer active one.
static bool clearActiveLocation(LocationState* s) {
    LocationState* expected = s;
    return g_activeLocation.compare_exchange_strong(expected, nullptr);
}

#endif // KOALA_ANDROID

// ---------------------------------------------------------------------------
// Finalizer / create
// ---------------------------------------------------------------------------

static void deleteLocation(LocationState* s) {
    if (!s) return;
    // Hold the teardown barrier through stop+delete: an in-flight callback
    // has either completed or is blocked on the mutex and will re-validate
    // against the cleared live pointer, returning without touching the freed
    // state. StopLocating/stopLocationUpdates must not synchronously invoke
    // this module's own callbacks on the calling thread (they deliver on the
    // OS location thread), or this would self-deadlock.
    std::lock_guard<std::mutex> guard(g_locationTeardownMutex);
#if defined(KOALA_LINUX) || defined(KOALA_MACOS) || defined(KOALA_WINDOWS)
    linuxSimStop(s);
#endif
#if defined(KOALA_OHOS) && HAS_OHOS_LOCATION
    g_liveOhosLocation.store(nullptr);
    if (s->updating.load() && s->requestConfig) OH_Location_StopLocating(s->requestConfig);
    if (s->requestConfig) OH_Location_DestroyRequestConfig(s->requestConfig);
#endif
#if defined(KOALA_ANDROID)
    if (clearActiveLocation(s)) devicejni::stopLocationUpdates();
#endif
    wakeWaiters(s, "disposed");
    delete s;
}

KNativePointer impl_Location_GetFinalizer() {
    return fnPtr<LocationState>(&deleteLocation);
}
KOALA_INTEROP_DIRECT_0(Location_GetFinalizer, KNativePointer)

KNativePointer impl_Location_Create() {
#if defined(KOALA_ANDROID)
    devicejni::setLocationCallback(&onAndroidFix);
#endif
    return reinterpret_cast<KNativePointer>(new LocationState());
}
KOALA_INTEROP_DIRECT_0(Location_Create, KNativePointer)

// ---------------------------------------------------------------------------
// isLocationEnabled
// ---------------------------------------------------------------------------

KInt impl_Location_IsLocationEnabled(KNativePointer self) {
    auto* s = reinterpret_cast<LocationState*>(self);
#if defined(KOALA_OHOS) && HAS_OHOS_LOCATION
    bool enabled = false;
    Location_ResultCode rc = OH_Location_IsLocatingEnabled(&enabled);
    if (rc != LOCATION_SUCCESS) {
        mapOhosLocationResult(rc, s);
        return -1;
    }
    return enabled ? 1 : 0;
#elif defined(KOALA_ANDROID)
    (void)s;
    return devicejni::isLocationEnabled(); // 1/0/-1
#else
    (void)s;
    return deviceSimulationEnabled() ? 1 : 0;
#endif
}
KOALA_INTEROP_DIRECT_1(Location_IsLocationEnabled, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// checkPermission
// ---------------------------------------------------------------------------

KInt impl_Location_CheckPermission(KNativePointer self) {
#if defined(KOALA_OHOS) && HAS_OHOS_ACCESS_TOKEN
    (void)self;
    // Approximate + precise location: the location APIs we expose need at
    // least the coarse grant. System apps may hold more; treat either.
    if (OH_AT_CheckSelfPermission("ohos.permission.LOCATION")) return 1;
    if (OH_AT_CheckSelfPermission("ohos.permission.APPROXIMATELY_LOCATION")) return 1;
    return 0;
#elif defined(KOALA_ANDROID)
    (void)self;
    // DeviceBridge: 2 = fine, 1 = coarse, 0 = none, -1 unknown. The IDL
    // contract is 1 granted / 0 denied / -1 unknown.
    int granted = devicejni::checkLocationPermission();
    return granted > 0 ? 1 : granted;
#else
    (void)self;
    return deviceSimulationEnabled() ? 1 : -1;
#endif
}
KOALA_INTEROP_DIRECT_1(Location_CheckPermission, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// startLocationUpdates / stopLocationUpdates / isUpdating
// ---------------------------------------------------------------------------

KInt impl_Location_StartLocationUpdates(KNativePointer self, KInt intervalSec, KInt useScene) {
    auto* s = reinterpret_cast<LocationState*>(self);
    if (intervalSec < 1) {
        s->setError(DEVICE_ERROR_INVALID_PARAM, "intervalSec must be >= 1 second");
        return DEVICE_ERROR_INVALID_PARAM;
    }
    if (s->updating.load()) {
        s->setError(DEVICE_OK, "");
        return DEVICE_OK; // idempotent restart
    }

#if defined(KOALA_OHOS) && HAS_OHOS_LOCATION
    if (!s->requestConfig) s->requestConfig = OH_Location_CreateRequestConfig();
    if (!s->requestConfig) {
        s->setError(DEVICE_ERROR_SERVICE_UNAVAILABLE, "failed to allocate request config");
        return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    }
    OH_LocationRequestConfig_SetInterval(s->requestConfig, intervalSec);
    OH_LocationRequestConfig_SetUseScene(s->requestConfig, ohosUseScene(useScene));
    OH_LocationRequestConfig_SetCallback(s->requestConfig, onOhosLocationFix, s);
    Location_ResultCode rc = OH_Location_StartLocating(s->requestConfig);
    if (rc != LOCATION_SUCCESS) return mapOhosLocationResult(rc, s);
    g_liveOhosLocation.store(s);
    s->updating.store(true);
    return DEVICE_OK;
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) {
        s->setError(DEVICE_ERROR_SERVICE_UNAVAILABLE,
                    "no Android context (ForeignContext not provided)");
        return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    }
    if (devicejni::checkLocationPermission() == 0) {
        s->setError(DEVICE_ERROR_PERMISSION_DENIED,
                    "location permission not granted (request ACCESS_FINE_LOCATION at runtime)");
        return DEVICE_ERROR_PERMISSION_DENIED;
    }
    if (!devicejni::startLocationUpdates(intervalSec, useScene)) {
        s->setError(DEVICE_ERROR_SERVICE_UNAVAILABLE,
                    "LocationManager rejected the request (no enabled provider)");
        return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    }
    s->updating.store(true);
    g_activeLocation.store(s);
    return DEVICE_OK;
#else
    if (!deviceSimulationEnabled()) {
        s->setError(DEVICE_ERROR_UNSUPPORTED,
                    "no location backend on desktop; set ARKTSX_DEVICE_SIMULATE=1 for the simulated backend");
        return DEVICE_ERROR_UNSUPPORTED;
    }
    s->updating.store(true);
    return linuxSimStart(s, intervalSec);
#endif
}
KOALA_INTEROP_DIRECT_3(Location_StartLocationUpdates, KInt, KNativePointer, KInt, KInt)

KInt impl_Location_StopLocationUpdates(KVMContext /*vmContext*/, KNativePointer self) {
    auto* s = reinterpret_cast<LocationState*>(self);
    if (!s->updating.load()) {
        s->setError(DEVICE_OK, "");
        return DEVICE_OK;
    }
#if defined(KOALA_OHOS) && HAS_OHOS_LOCATION
    Location_ResultCode rc = OH_Location_StopLocating(s->requestConfig);
    if (rc != LOCATION_SUCCESS) return mapOhosLocationResult(rc, s);
#elif defined(KOALA_ANDROID)
    if (clearActiveLocation(s)) devicejni::stopLocationUpdates();
#else
    linuxSimStop(s);
#endif
    s->updating.store(false);
    // Managed awaiters must not hang on a stopped stream.
    wakeWaiters(s, "stopped");
    s->setError(DEVICE_OK, "");
    return DEVICE_OK;
}
KOALA_INTEROP_CTX_1(Location_StopLocationUpdates, KInt, KNativePointer)

KInt impl_Location_IsUpdating(KNativePointer self) {
    auto* s = reinterpret_cast<LocationState*>(self);
    return s->updating.load() ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(Location_IsUpdating, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// waitForLocation — Deferred Promise (camera/audio pattern)
// ---------------------------------------------------------------------------

KVMObjectHandle impl_Location_WaitForLocation(KVMContext vmContext, KNativePointer self) {
    auto* s = reinterpret_cast<LocationState*>(self);
    KVMObjectHandle result = nullptr;

    // Supersede any previous waiter by waking it; the facade's post-wake
    // state check keeps semantics honest. Native reject is unusable (see
    // wakeWaiters).
    KVMDeferred* previous = s->waitDeferred.exchange(nullptr);
    if (previous) previous->resolve(previous, nullptr, 0);

    if (!s->updating.load()) {
        auto deferred = CreateDeferred(vmContext, &result);
        deferred->resolve(deferred, nullptr, 0);
        return result;
    }

    std::lock_guard<std::mutex> lock(s->mutex);
    if (s->currentVersion > s->deliveredVersion) {
        s->deliveredVersion = s->currentVersion;
        auto deferred = CreateDeferred(vmContext, &result);
        deferred->resolve(deferred, nullptr, 0);
        return result;
    }

    auto deferred = CreateDeferred(vmContext, &result);
    s->waitDeferred.store(deferred);
    return result;
}
KOALA_INTEROP_CTX_1(Location_WaitForLocation, KVMObjectHandle, KNativePointer)

void impl_Location_UnblockWaitForLocation(KVMContext /*vmContext*/, KNativePointer self) {
    auto* s = reinterpret_cast<LocationState*>(self);
    wakeWaiters(s, "unblocked");
}
KOALA_INTEROP_CTX_V1(Location_UnblockWaitForLocation, KNativePointer)

// ---------------------------------------------------------------------------
// Fix accessors
// ---------------------------------------------------------------------------

static LocationFix snapshotFix(LocationState* s) {
    std::lock_guard<std::mutex> lock(s->mutex);
    return s->last;
}

KDouble impl_Location_GetLatitude(KNativePointer self) {
    return snapshotFix(reinterpret_cast<LocationState*>(self)).latitude;
}
KOALA_INTEROP_DIRECT_1(Location_GetLatitude, KDouble, KNativePointer)

KDouble impl_Location_GetLongitude(KNativePointer self) {
    return snapshotFix(reinterpret_cast<LocationState*>(self)).longitude;
}
KOALA_INTEROP_DIRECT_1(Location_GetLongitude, KDouble, KNativePointer)

KDouble impl_Location_GetAltitude(KNativePointer self) {
    return snapshotFix(reinterpret_cast<LocationState*>(self)).altitude;
}
KOALA_INTEROP_DIRECT_1(Location_GetAltitude, KDouble, KNativePointer)

KDouble impl_Location_GetAccuracy(KNativePointer self) {
    return snapshotFix(reinterpret_cast<LocationState*>(self)).accuracy;
}
KOALA_INTEROP_DIRECT_1(Location_GetAccuracy, KDouble, KNativePointer)

KDouble impl_Location_GetSpeed(KNativePointer self) {
    return snapshotFix(reinterpret_cast<LocationState*>(self)).speed;
}
KOALA_INTEROP_DIRECT_1(Location_GetSpeed, KDouble, KNativePointer)

KDouble impl_Location_GetDirection(KNativePointer self) {
    return snapshotFix(reinterpret_cast<LocationState*>(self)).direction;
}
KOALA_INTEROP_DIRECT_1(Location_GetDirection, KDouble, KNativePointer)

KLong impl_Location_GetTimeForFix(KNativePointer self) {
    return (KLong)snapshotFix(reinterpret_cast<LocationState*>(self)).timeForFix;
}
KOALA_INTEROP_DIRECT_1(Location_GetTimeForFix, KLong, KNativePointer)

KInt impl_Location_GetSourceType(KNativePointer self) {
    return snapshotFix(reinterpret_cast<LocationState*>(self)).sourceType;
}
KOALA_INTEROP_DIRECT_1(Location_GetSourceType, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// Error accessors
// ---------------------------------------------------------------------------

KInt impl_Location_GetLastErrorCode(KNativePointer self) {
    return reinterpret_cast<LocationState*>(self)->lastError;
}
KOALA_INTEROP_DIRECT_1(Location_GetLastErrorCode, KInt, KNativePointer)

KStringPtr impl_Location_GetLastErrorText(KNativePointer self) {
    return makeString(reinterpret_cast<LocationState*>(self)->lastErrorText);
}
KOALA_INTEROP_1(Location_GetLastErrorText, KStringPtr, KNativePointer)
