/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// Motion and environment sensors with discovery. Extends the Location
// deferred-promise pattern to multiple concurrent streams: one "doorbell"
// deferred for all types plus per-type version counters (see Sensor.idl).
//
// Keep this file pure C++: platform backends inject only through
// deliverSample() and the start/stop paths, so a future iOS backend lands as
// a separate ObjC++ TU selected in meson.build (like android_sources) without
// touching the state machine. Type codes below are OURS, never a platform's.

#include "device-interop.h"

#include <chrono>
#include <thread>
#include <vector>

#if defined(KOALA_ANDROID)
#include "android/DeviceJni.h"
#endif

// Desktop (linux/macos/windows) gets the deterministic simulated backend;
// device platforms get their native one.
#if defined(KOALA_OHOS) || defined(KOALA_ANDROID)
#define DEVICE_SENSOR_NATIVE_BACKEND 1
#else
#define DEVICE_SENSOR_SIM_BACKEND 1
#endif

static KStringPtr makeString(const std::string& str) {
    return KStringPtr(str.c_str(), str.length(), true);
}

// Our cross-platform sensor type codes — must match SensorType in
// lib/sensors.ets. The numbering is ours so an iOS backend can map onto
// CoreMotion later without an API break.
enum SensorTypeId {
    kSensorAccelerometer = 1,
    kSensorGyroscope = 2,
    kSensorMagneticField = 3,
    kSensorOrientation = 4,
    kSensorAmbientLight = 5,
    kSensorProximity = 6,
    kSensorPressure = 7,
    kSensorGravity = 8,
    kSensorLinearAcceleration = 9,
    kSensorRotationVector = 10,
    kSensorGameRotationVector = 11,
    kSensorPedometer = 12,
    kSensorOther = 255, // discovered but not subscribable
};

static const int kSensorTypeCount = 13; // valid ids: 1..12

static bool validSensorType(int typeId) {
    return typeId >= 1 && typeId < kSensorTypeCount;
}

struct SensorDesc {
    std::string name;
    std::string vendor;
    int ourType{kSensorOther};
    int platformType{0};
    double resolution{0.0};
    double minRateHz{0.0};
    double maxRateHz{0.0};
};

struct SensorSub {
    bool active{false};
    // currentVersion is bumped by backends on every sample; the doorbell
    // resolves while currentVersion > deliveredVersion for any active type.
    uint32_t currentVersion{0};
    uint32_t deliveredVersion{0};
    double values[8]{};
    int valueCount{0};
    int64_t timestampNs{0};
    int accuracy{-1};

#if defined(KOALA_OHOS) && HAS_OHOS_SENSOR
    Sensor_SubscriptionId* subscriptionId{nullptr};
    Sensor_SubscriptionAttribute* subscriptionAttribute{nullptr};
    Sensor_Subscriber* subscriber{nullptr};
#endif
#if defined(DEVICE_SENSOR_SIM_BACKEND)
    // Deterministic signal keyed by per-type sample index.
    uint64_t sampleIndex{0};
    int64_t nextDueMs{0};
    int64_t intervalMs{1000};
#endif
};

struct SensorState {
    std::mutex mutex;
    SensorSub subs[kSensorTypeCount];
    // Discovery snapshot, filled on first query (sensors are not
    // hot-pluggable). Guarded by mutex on OHOS/sim; Android queries the
    // bridge per index instead.
    bool discoveryLoaded{false};
    std::vector<SensorDesc> discovery;
    int lastError{DEVICE_OK};
    std::string lastErrorText;

    // Doorbell deferred: resolved from backend threads, created on the VM
    // thread. One for all types — the managed side polls per-type versions
    // after waking.
    std::atomic<KVMDeferred*> waitDeferred{nullptr};

    void setError(int code, const std::string& text) {
        lastError = code;
        lastErrorText = text;
    }

#if defined(DEVICE_SENSOR_SIM_BACKEND)
    std::thread simThread;
    std::atomic<bool> simRunning{false};
#endif
};

// Android and OHOS both need a process-global routing pointer: the OHOS
// Sensor_EventCallback signature carries no user data, and Android events
// arrive through the single DeviceBridge listener. Last starter wins; stop
// paths only tear platform listeners down when they still own it.
#if defined(KOALA_ANDROID) || (defined(KOALA_OHOS) && HAS_OHOS_SENSOR)
static std::atomic<SensorState*> g_activeSensor{nullptr};
#endif

// Teardown barrier between the platform sensor callbacks and the GC
// finalizer. Both backends reach the state through g_activeSensor (a raw
// pointer), so a per-instance "tearing down" flag cannot close the race — a
// callback that already loaded the pointer would read the flag from freed
// memory, and the OHOS window is widened by four OH_SensorEvent_Get* NDK
// calls between load and use at rates up to hundreds of Hz. Every callback
// and deleteSensor() serialize on this process-wide mutex (static storage:
// it outlives every state) and re-validate the receiver against
// g_activeSensor under it. Instance-scoped is impossible because neither
// callback signature carries a receiver. Nobody acquires this mutex while
// holding SensorState::mutex (deliverSample is leaf-level), so there is no
// lock-order inversion; the simulation thread is joined before delete and
// never takes this mutex.
static std::mutex g_sensorTeardownMutex;

// Caller must hold s->mutex. Returns a deferred to resolve outside the lock
// (or nullptr).
static KVMDeferred* deliverSampleLocked(SensorState* s, int typeId, const double* values,
                                        int count, int64_t timestampNs, int accuracy) {
    if (!validSensorType(typeId) || count < 0 || values == nullptr) return nullptr;
    if (count > 8) count = 8;
    SensorSub& sub = s->subs[typeId];
    for (int i = 0; i < count; i++) sub.values[i] = values[i];
    sub.valueCount = count;
    sub.timestampNs = timestampNs;
    sub.accuracy = accuracy;
    sub.currentVersion++;
    KVMDeferred* toResolve = s->waitDeferred.exchange(nullptr);
    // Latch only on resolve: a sample arriving with no waiter stays "fresh"
    // so late subscribers and the re-arm fast path still see it.
    if (toResolve) sub.deliveredVersion = sub.currentVersion;
    return toResolve;
}

// Deliver a sample from any backend thread.
static void deliverSample(SensorState* s, int typeId, const double* values, int count,
                          int64_t timestampNs, int accuracy) {
    KVMDeferred* toResolve = nullptr;
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        toResolve = deliverSampleLocked(s, typeId, values, count, timestampNs, accuracy);
    }
    if (toResolve) toResolve->resolve(toResolve, nullptr, 0);
}

// Wake the doorbell without delivering: stop/dispose paths resolve (never
// reject — the ANI rejectDeferred path fatals on a null error) and the
// managed facade re-checks per-type activity after waking.
static void wakeDoorbell(SensorState* s) {
    KVMDeferred* toWake = s->waitDeferred.exchange(nullptr);
    if (toWake) toWake->resolve(toWake, nullptr, 0);
}

static bool anySubActive(SensorState* s) {
    std::lock_guard<std::mutex> lock(s->mutex);
    for (int t = 1; t < kSensorTypeCount; t++) {
        if (s->subs[t].active) return true;
    }
    return false;
}

// ---------------------------------------------------------------------------
// OHOS backend — libohsensor.so
// ---------------------------------------------------------------------------

#if defined(KOALA_OHOS) && HAS_OHOS_SENSOR

static Sensor_Type oursToOhosType(int ourType) {
    switch (ourType) {
        case kSensorAccelerometer: return SENSOR_TYPE_ACCELEROMETER;
        case kSensorGyroscope: return SENSOR_TYPE_GYROSCOPE;
        case kSensorMagneticField: return SENSOR_TYPE_MAGNETIC_FIELD;
        case kSensorOrientation: return SENSOR_TYPE_ORIENTATION;
        case kSensorAmbientLight: return SENSOR_TYPE_AMBIENT_LIGHT;
        case kSensorProximity: return SENSOR_TYPE_PROXIMITY;
        case kSensorPressure: return SENSOR_TYPE_BAROMETER;
        case kSensorGravity: return SENSOR_TYPE_GRAVITY;
        case kSensorLinearAcceleration: return SENSOR_TYPE_LINEAR_ACCELERATION;
        case kSensorRotationVector: return SENSOR_TYPE_ROTATION_VECTOR;
        case kSensorGameRotationVector: return SENSOR_TYPE_GAME_ROTATION_VECTOR;
        case kSensorPedometer: return SENSOR_TYPE_PEDOMETER;
        default: return SENSOR_TYPE_ACCELEROMETER; // callers pre-validate
    }
}

static int ohosTypeToOurs(int ohosType) {
    switch (ohosType) {
        case SENSOR_TYPE_ACCELEROMETER: return kSensorAccelerometer;
        case SENSOR_TYPE_GYROSCOPE: return kSensorGyroscope;
        case SENSOR_TYPE_MAGNETIC_FIELD: return kSensorMagneticField;
        case SENSOR_TYPE_ORIENTATION: return kSensorOrientation;
        case SENSOR_TYPE_AMBIENT_LIGHT: return kSensorAmbientLight;
        case SENSOR_TYPE_PROXIMITY: return kSensorProximity;
        case SENSOR_TYPE_BAROMETER: return kSensorPressure;
        case SENSOR_TYPE_GRAVITY: return kSensorGravity;
        case SENSOR_TYPE_LINEAR_ACCELERATION: return kSensorLinearAcceleration;
        case SENSOR_TYPE_ROTATION_VECTOR: return kSensorRotationVector;
        case SENSOR_TYPE_GAME_ROTATION_VECTOR: return kSensorGameRotationVector;
        case SENSOR_TYPE_PEDOMETER: return kSensorPedometer;
        default: return kSensorOther; // e.g. HALL, HEART_RATE: discoverable
    }
}

// The callback signature carries no user data — events route through
// g_activeSensor.
static void onOhosSensorEvent(Sensor_Event* event) {
    SensorState* s = g_activeSensor.load();
    if (!s) return;
    // Teardown barrier (see g_sensorTeardownMutex): re-validate under the
    // lock — once deleteSensor has cleared g_activeSensor, no callback may
    // touch the freed state, not even to read a flag from it.
    std::lock_guard<std::mutex> guard(g_sensorTeardownMutex);
    if (g_activeSensor.load() != s) return;
    if (!event) return;
    Sensor_Type type = SENSOR_TYPE_ACCELEROMETER;
    int64_t timestamp = 0;
    Sensor_Accuracy accuracy = SENSOR_ACCURACY_UNRELIABLE;
    float* data = nullptr;
    uint32_t length = 0;
    if (OH_SensorEvent_GetType(event, &type) != SENSOR_SUCCESS) return;
    if (OH_SensorEvent_GetTimestamp(event, &timestamp) != SENSOR_SUCCESS) return;
    if (OH_SensorEvent_GetAccuracy(event, &accuracy) != SENSOR_SUCCESS) return;
    if (OH_SensorEvent_GetData(event, &data, &length) != SENSOR_SUCCESS || !data) return;
    double values[8];
    uint32_t count = length < 8 ? length : 8;
    for (uint32_t i = 0; i < count; i++) values[i] = (double)data[i];
    deliverSample(s, ohosTypeToOurs((int)type), values, (int)count, timestamp, (int)accuracy);
}

static int mapOhosSensorResult(Sensor_Result rc, SensorState* s) {
    switch (rc) {
        case SENSOR_SUCCESS:
            return DEVICE_OK;
        case SENSOR_PERMISSION_DENIED:
            s->setError(DEVICE_ERROR_PERMISSION_DENIED,
                        "sensor permission denied (OHOS code 201; declare e.g. "
                        "ohos.permission.ACCELEROMETER in module.json5)");
            return DEVICE_ERROR_PERMISSION_DENIED;
        case SENSOR_PARAMETER_ERROR:
            s->setError(DEVICE_ERROR_INVALID_PARAM,
                        "invalid sensor parameter (OHOS code 401)");
            return DEVICE_ERROR_INVALID_PARAM;
        case SENSOR_SERVICE_EXCEPTION:
            s->setError(DEVICE_ERROR_SERVICE_UNAVAILABLE,
                        "sensor service exception (OHOS code 14500101)");
            return DEVICE_ERROR_SERVICE_UNAVAILABLE;
        default:
            s->setError(DEVICE_ERROR_PLATFORM,
                        "OHOS sensor error code " + std::to_string((int)rc));
            return DEVICE_ERROR_PLATFORM;
    }
}

// Name/vendor getters use the (buffer, length) convention with length as
// capacity in / written out.
static std::string ohosSensorString(
        int32_t (*getter)(Sensor_Info*, char*, uint32_t*), Sensor_Info* info) {
    char buffer[128];
    uint32_t length = sizeof(buffer);
    if (getter(info, buffer, &length) != SENSOR_SUCCESS) return "";
    return std::string(buffer, strnlen(buffer, sizeof(buffer)));
}

// Caller must hold s->mutex.
static void loadOhosDiscovery(SensorState* s) {
    if (s->discoveryLoaded) return;
    s->discoveryLoaded = true;
    uint32_t count = 0;
    if (OH_Sensor_GetInfos(nullptr, &count) != SENSOR_SUCCESS || count == 0) return;
    Sensor_Info** infos = OH_Sensor_CreateInfos(count);
    if (!infos) return;
    if (OH_Sensor_GetInfos(infos, &count) == SENSOR_SUCCESS) {
        for (uint32_t i = 0; i < count; i++) {
            SensorDesc d;
            d.name = ohosSensorString(&OH_SensorInfo_GetName, infos[i]);
            d.vendor = ohosSensorString(&OH_SensorInfo_GetVendorName, infos[i]);
            Sensor_Type type = SENSOR_TYPE_ACCELEROMETER;
            if (OH_SensorInfo_GetType(infos[i], &type) == SENSOR_SUCCESS) {
                d.ourType = ohosTypeToOurs((int)type);
                d.platformType = (int)type;
            }
            float resolution = 0.0f;
            if (OH_SensorInfo_GetResolution(infos[i], &resolution) == SENSOR_SUCCESS)
                d.resolution = (double)resolution;
            int64_t minIntervalNs = 0;
            int64_t maxIntervalNs = 0;
            // Intervals are nanoseconds; rates are their reciprocals.
            if (OH_SensorInfo_GetMinSamplingInterval(infos[i], &minIntervalNs) ==
                        SENSOR_SUCCESS &&
                minIntervalNs > 0)
                d.maxRateHz = 1e9 / (double)minIntervalNs;
            if (OH_SensorInfo_GetMaxSamplingInterval(infos[i], &maxIntervalNs) ==
                        SENSOR_SUCCESS &&
                maxIntervalNs > 0)
                d.minRateHz = 1e9 / (double)maxIntervalNs;
            s->discovery.push_back(d);
        }
    }
    OH_Sensor_DestroyInfos(infos, count);
}

#endif // KOALA_OHOS && HAS_OHOS_SENSOR

// ---------------------------------------------------------------------------
// Desktop backend — deterministic simulated sensors (qa fixture / dev loop)
// ---------------------------------------------------------------------------

#if defined(DEVICE_SENSOR_SIM_BACKEND)

static const SensorDesc kSimSensors[] = {
    {"sim-accelerometer", "arktsx", kSensorAccelerometer, kSensorAccelerometer, 0.01, 1.0,
     100.0},
    {"sim-gyroscope", "arktsx", kSensorGyroscope, kSensorGyroscope, 0.001, 1.0, 100.0},
    {"sim-magnetic-field", "arktsx", kSensorMagneticField, kSensorMagneticField, 0.01, 1.0,
     50.0},
    {"sim-orientation", "arktsx", kSensorOrientation, kSensorOrientation, 0.01, 1.0, 50.0},
    {"sim-ambient-light", "arktsx", kSensorAmbientLight, kSensorAmbientLight, 1.0, 1.0, 25.0},
    {"sim-proximity", "arktsx", kSensorProximity, kSensorProximity, 1.0, 1.0, 10.0},
};

static int64_t nowMs() {
    return (int64_t)std::chrono::duration_cast<std::chrono::milliseconds>(
                   std::chrono::steady_clock::now().time_since_epoch())
            .count();
}

static int64_t nowNs() {
    return (int64_t)std::chrono::duration_cast<std::chrono::nanoseconds>(
                   std::chrono::steady_clock::now().time_since_epoch())
            .count();
}

// Deterministic signals keyed by per-type sample index: a test can rely on
// the shape (accel Z near gravity) without timing assumptions.
static void simSample(int typeId, uint64_t n, double* out, int& count, int64_t& timestampNs) {
    const double p = (double)n;
    count = 3;
    timestampNs = nowNs();
    switch (typeId) {
        case kSensorAccelerometer:
            out[0] = 0.5 * sin(p);
            out[1] = 0.5 * cos(p);
            out[2] = 9.81 + 0.1 * sin(p);
            break;
        case kSensorGyroscope:
            out[0] = sin(p * 0.1);
            out[1] = cos(p * 0.1);
            out[2] = 0.25 * sin(p * 0.05);
            break;
        case kSensorMagneticField:
            out[0] = 25.0 + 2.0 * sin(p * 0.1);
            out[1] = 5.0 + 2.0 * cos(p * 0.1);
            out[2] = -40.0 + 2.0 * sin(p * 0.2);
            break;
        case kSensorOrientation: // degrees
            out[0] = 90.0 + 30.0 * sin(p * 0.1);
            out[1] = 10.0 + 10.0 * cos(p * 0.1);
            out[2] = 0.0;
            break;
        case kSensorAmbientLight:
            out[0] = 400.0 + 50.0 * sin(p * 0.1);
            count = 1;
            break;
        case kSensorProximity:
            out[0] = 5.0; // cm
            count = 1;
            break;
        default:
            count = 0;
            break;
    }
}

// One thread serves every active subscription; each type fires when its
// interval elapses. Ticks in 100 ms slices so stop() joins quickly.
static void simThreadLoop(SensorState* s) {
    while (s->simRunning.load()) {
        const int64_t now = nowMs();
        for (int t = 1; t < kSensorTypeCount; t++) {
            KVMDeferred* toResolve = nullptr;
            {
                std::lock_guard<std::mutex> lock(s->mutex);
                SensorSub& sub = s->subs[t];
                if (!sub.active || now < sub.nextDueMs) continue;
                double values[8];
                int count = 0;
                int64_t timestampNs = 0;
                simSample(t, sub.sampleIndex++, values, count, timestampNs);
                sub.nextDueMs = now + sub.intervalMs;
                toResolve = deliverSampleLocked(s, t, values, count, timestampNs, 3);
            }
            if (toResolve) toResolve->resolve(toResolve, nullptr, 0);
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
    }
}

// Caller must hold s->mutex.
static void loadSimDiscovery(SensorState* s) {
    if (s->discoveryLoaded) return;
    s->discoveryLoaded = true;
    for (const SensorDesc& d : kSimSensors) s->discovery.push_back(d);
}

#endif // DEVICE_SENSOR_SIM_BACKEND

// ---------------------------------------------------------------------------
// Android backend routing — DeviceBridge delivers on the main looper thread
// ---------------------------------------------------------------------------

#if defined(KOALA_ANDROID)

static void onAndroidSensorSample(int typeId, const double* values, int count,
                                  int64_t timestampNs, int accuracy) {
    SensorState* s = g_activeSensor.load();
    if (!s) return;
    // Teardown barrier (see g_sensorTeardownMutex): re-validate under the
    // lock — the finalizer clears g_activeSensor before freeing the state,
    // so a callback that loaded the pointer just before must bail here
    // instead of dereferencing freed memory.
    std::lock_guard<std::mutex> guard(g_sensorTeardownMutex);
    if (g_activeSensor.load() != s) return;
    deliverSample(s, typeId, values, count, timestampNs, accuracy);
}

// True when `s` was the active receiver: only then may the Kotlin listeners
// be torn down (a superseded instance must not stop the new owner's streams).
static bool clearActiveSensor(SensorState* s) {
    SensorState* expected = s;
    return g_activeSensor.compare_exchange_strong(expected, nullptr);
}

#endif // KOALA_ANDROID

// ---------------------------------------------------------------------------
// Deactivate one type: platform teardown outside the state mutex. Returns
// true when this call actually stopped an active subscription.
// ---------------------------------------------------------------------------

static bool deactivateType(SensorState* s, int typeId) {
    bool wasActive = false;
#if defined(KOALA_OHOS) && HAS_OHOS_SENSOR
    Sensor_SubscriptionId* id = nullptr;
    Sensor_SubscriptionAttribute* attribute = nullptr;
    Sensor_Subscriber* subscriber = nullptr;
#endif
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        SensorSub& sub = s->subs[typeId];
        wasActive = sub.active;
        sub.active = false;
#if defined(KOALA_OHOS) && HAS_OHOS_SENSOR
        id = sub.subscriptionId;
        attribute = sub.subscriptionAttribute;
        subscriber = sub.subscriber;
        sub.subscriptionId = nullptr;
        sub.subscriptionAttribute = nullptr;
        sub.subscriber = nullptr;
#endif
    }
    if (!wasActive) return false;
#if defined(KOALA_OHOS) && HAS_OHOS_SENSOR
    if (id && subscriber) OH_Sensor_Unsubscribe(id, subscriber);
    if (id) OH_Sensor_DestroySubscriptionId(id);
    if (attribute) OH_Sensor_DestroySubscriptionAttribute(attribute);
    if (subscriber) OH_Sensor_DestroySubscriber(subscriber);
    if (!anySubActive(s)) {
        SensorState* expected = s;
        g_activeSensor.compare_exchange_strong(expected, nullptr);
    }
#elif defined(KOALA_ANDROID)
    // Only the active receiver may remove the bridge listeners.
    if (clearActiveSensor(s)) {
        devicejni::stopSensor(typeId);
        if (anySubActive(s)) g_activeSensor.store(s); // other types still live
    }
#endif
    return true;
}

// ---------------------------------------------------------------------------
// Finalizer / create
// ---------------------------------------------------------------------------

static void deleteSensor(SensorState* s) {
    if (!s) return;
    // Hold the teardown barrier through deactivate+join+delete: an in-flight
    // platform callback has either completed or is blocked on the mutex and
    // will re-validate against the cleared g_activeSensor, returning without
    // touching the freed state. deactivateType's platform calls
    // (OH_Sensor_Unsubscribe / DeviceBridge) deliver on the OS sensor thread
    // or main looper, not the calling thread, so this cannot self-deadlock;
    // the simulation thread never takes this mutex and is joined before the
    // delete.
    std::lock_guard<std::mutex> guard(g_sensorTeardownMutex);
    for (int t = 1; t < kSensorTypeCount; t++) {
        deactivateType(s, t);
    }
#if defined(DEVICE_SENSOR_SIM_BACKEND)
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        s->simRunning.store(false);
    }
    if (s->simThread.joinable()) s->simThread.join();
#endif
    wakeDoorbell(s);
    delete s;
}

KNativePointer impl_Sensor_GetFinalizer() {
    return fnPtr<SensorState>(&deleteSensor);
}
KOALA_INTEROP_DIRECT_0(Sensor_GetFinalizer, KNativePointer)

KNativePointer impl_Sensor_Create() {
#if defined(KOALA_ANDROID)
    devicejni::setSensorCallback(&onAndroidSensorSample);
#endif
    return reinterpret_cast<KNativePointer>(new SensorState());
}
KOALA_INTEROP_DIRECT_0(Sensor_Create, KNativePointer)

// ---------------------------------------------------------------------------
// Discovery
// ---------------------------------------------------------------------------

// Caller must hold s->mutex (Android does not use the cache).
static void ensureDiscovery(SensorState* s) {
#if defined(KOALA_OHOS) && HAS_OHOS_SENSOR
    loadOhosDiscovery(s);
#elif defined(DEVICE_SENSOR_SIM_BACKEND)
    loadSimDiscovery(s);
#endif
}

// Caller must hold s->mutex.
static bool discoveryHasType(SensorState* s, int ourType) {
    for (const SensorDesc& d : s->discovery) {
        if (d.ourType == ourType) return true;
    }
    return false;
}

KInt impl_Sensor_GetSensorCount(KNativePointer self) {
    auto* s = reinterpret_cast<SensorState*>(self);
#if defined(KOALA_ANDROID)
    if (!devicejni::available()) return 0;
    return devicejni::getSensorCount();
#else
    std::lock_guard<std::mutex> lock(s->mutex);
    ensureDiscovery(s);
    return (KInt)s->discovery.size();
#endif
}
KOALA_INTEROP_DIRECT_1(Sensor_GetSensorCount, KInt, KNativePointer)

static SensorDesc discoveryAt(SensorState* s, int index) {
    std::lock_guard<std::mutex> lock(s->mutex);
    ensureDiscovery(s);
    if (index < 0 || (size_t)index >= s->discovery.size()) return SensorDesc();
    return s->discovery[(size_t)index];
}

KStringPtr impl_Sensor_GetSensorName(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SensorState*>(self);
#if defined(KOALA_ANDROID)
    if (devicejni::available()) return makeString(devicejni::getSensorName((int)index));
    return makeString("");
#else
    return makeString(discoveryAt(s, (int)index).name);
#endif
}
KOALA_INTEROP_2(Sensor_GetSensorName, KStringPtr, KNativePointer, KInt)

KInt impl_Sensor_GetSensorType(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SensorState*>(self);
#if defined(KOALA_ANDROID)
    if (devicejni::available()) return devicejni::getSensorType((int)index);
    return kSensorOther;
#else
    return discoveryAt(s, (int)index).ourType;
#endif
}
KOALA_INTEROP_DIRECT_2(Sensor_GetSensorType, KInt, KNativePointer, KInt)

KInt impl_Sensor_GetSensorPlatformType(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SensorState*>(self);
#if defined(KOALA_ANDROID)
    if (devicejni::available()) return devicejni::getSensorPlatformType((int)index);
    return 0;
#else
    return discoveryAt(s, (int)index).platformType;
#endif
}
KOALA_INTEROP_DIRECT_2(Sensor_GetSensorPlatformType, KInt, KNativePointer, KInt)

KStringPtr impl_Sensor_GetSensorVendor(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SensorState*>(self);
#if defined(KOALA_ANDROID)
    if (devicejni::available()) return makeString(devicejni::getSensorVendor((int)index));
    return makeString("");
#else
    return makeString(discoveryAt(s, (int)index).vendor);
#endif
}
KOALA_INTEROP_2(Sensor_GetSensorVendor, KStringPtr, KNativePointer, KInt)

KDouble impl_Sensor_GetSensorResolution(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SensorState*>(self);
#if defined(KOALA_ANDROID)
    if (devicejni::available()) return devicejni::getSensorResolution((int)index);
    return 0.0;
#else
    return discoveryAt(s, (int)index).resolution;
#endif
}
KOALA_INTEROP_DIRECT_2(Sensor_GetSensorResolution, KDouble, KNativePointer, KInt)

KDouble impl_Sensor_GetSensorMinRateHz(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SensorState*>(self);
#if defined(KOALA_ANDROID)
    if (devicejni::available()) return devicejni::getSensorMinRateHz((int)index);
    return 0.0;
#else
    return discoveryAt(s, (int)index).minRateHz;
#endif
}
KOALA_INTEROP_DIRECT_2(Sensor_GetSensorMinRateHz, KDouble, KNativePointer, KInt)

KDouble impl_Sensor_GetSensorMaxRateHz(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SensorState*>(self);
#if defined(KOALA_ANDROID)
    if (devicejni::available()) return devicejni::getSensorMaxRateHz((int)index);
    return 0.0;
#else
    return discoveryAt(s, (int)index).maxRateHz;
#endif
}
KOALA_INTEROP_DIRECT_2(Sensor_GetSensorMaxRateHz, KDouble, KNativePointer, KInt)

KInt impl_Sensor_IsSensorAvailable(KNativePointer self, KInt typeId) {
    auto* s = reinterpret_cast<SensorState*>(self);
    if (!validSensorType(typeId)) return 0;
#if defined(KOALA_ANDROID)
    if (!devicejni::available()) return -1;
    return devicejni::isSensorAvailable((int)typeId);
#else
    std::lock_guard<std::mutex> lock(s->mutex);
    ensureDiscovery(s);
    return discoveryHasType(s, (int)typeId) ? 1 : 0;
#endif
}
KOALA_INTEROP_DIRECT_2(Sensor_IsSensorAvailable, KInt, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// startSensor / stopSensor / isSensorActive
// ---------------------------------------------------------------------------

KInt impl_Sensor_StartSensor(KNativePointer self, KInt typeId, KInt rateHz) {
    auto* s = reinterpret_cast<SensorState*>(self);
    if (typeId == kSensorOther) {
        s->setError(DEVICE_ERROR_UNSUPPORTED,
                    "sensor type is present but not subscribable (OTHER)");
        return DEVICE_ERROR_UNSUPPORTED;
    }
    if (!validSensorType(typeId)) {
        s->setError(DEVICE_ERROR_INVALID_PARAM, "unknown sensor type id");
        return DEVICE_ERROR_INVALID_PARAM;
    }
    if (rateHz < 1) {
        s->setError(DEVICE_ERROR_INVALID_PARAM, "rateHz must be >= 1");
        return DEVICE_ERROR_INVALID_PARAM;
    }
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        if (s->subs[typeId].active) {
            s->setError(DEVICE_OK, ""); // idempotent; the first rate wins
            return DEVICE_OK;
        }
#if !defined(KOALA_ANDROID)
        ensureDiscovery(s);
        if (!discoveryHasType(s, typeId)) {
            s->setError(DEVICE_ERROR_UNSUPPORTED, "no sensor of this type on the device");
            return DEVICE_ERROR_UNSUPPORTED;
        }
#endif
    }
#if defined(KOALA_ANDROID)
    // Android serves discovery per-index from the bridge (it is not cached in
    // SensorState), so the availability check goes to the bridge too.
    if (!devicejni::available() || !devicejni::isSensorAvailable(typeId)) {
        s->setError(DEVICE_ERROR_UNSUPPORTED, "no sensor of this type on the device");
        return DEVICE_ERROR_UNSUPPORTED;
    }
#endif

#if defined(KOALA_OHOS) && HAS_OHOS_SENSOR
    {
        Sensor_SubscriptionId* id = OH_Sensor_CreateSubscriptionId();
        Sensor_SubscriptionAttribute* attribute = OH_Sensor_CreateSubscriptionAttribute();
        Sensor_Subscriber* subscriber = OH_Sensor_CreateSubscriber();
        if (!id || !attribute || !subscriber) {
            if (id) OH_Sensor_DestroySubscriptionId(id);
            if (attribute) OH_Sensor_DestroySubscriptionAttribute(attribute);
            if (subscriber) OH_Sensor_DestroySubscriber(subscriber);
            s->setError(DEVICE_ERROR_SERVICE_UNAVAILABLE,
                        "failed to allocate sensor subscription");
            return DEVICE_ERROR_SERVICE_UNAVAILABLE;
        }
        OH_SensorSubscriptionId_SetType(id, oursToOhosType(typeId));
        // The callback signature has no user-data slot: route via the
        // process-global active instance.
        OH_SensorSubscriber_SetCallback(subscriber, &onOhosSensorEvent);
        OH_SensorSubscriptionAttribute_SetSamplingInterval(attribute,
                                                           (int64_t)(1e9 / (double)rateHz));
        Sensor_Result rc = OH_Sensor_Subscribe(id, attribute, subscriber);
        if (rc != SENSOR_SUCCESS) {
            OH_Sensor_DestroySubscriptionId(id);
            OH_Sensor_DestroySubscriptionAttribute(attribute);
            OH_Sensor_DestroySubscriber(subscriber);
            return mapOhosSensorResult(rc, s);
        }
        {
            std::lock_guard<std::mutex> lock(s->mutex);
            SensorSub& sub = s->subs[typeId];
            sub.subscriptionId = id;
            sub.subscriptionAttribute = attribute;
            sub.subscriber = subscriber;
            sub.active = true;
        }
        g_activeSensor.store(s);
        s->setError(DEVICE_OK, "");
        return DEVICE_OK;
    }
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) {
        s->setError(DEVICE_ERROR_SERVICE_UNAVAILABLE,
                    "no Android context (ForeignContext not provided)");
        return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    }
    if (!devicejni::isSensorAvailable(typeId)) {
        s->setError(DEVICE_ERROR_UNSUPPORTED, "no sensor of this type on the device");
        return DEVICE_ERROR_UNSUPPORTED;
    }
    if (!devicejni::startSensor(typeId, rateHz)) {
        s->setError(DEVICE_ERROR_SERVICE_UNAVAILABLE,
                    "SensorManager rejected the subscription");
        return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    }
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        s->subs[typeId].active = true;
    }
    g_activeSensor.store(s);
    s->setError(DEVICE_OK, "");
    return DEVICE_OK;
#else
    if (!deviceSimulationEnabled()) {
        s->setError(DEVICE_ERROR_UNSUPPORTED,
                    "no sensor backend on desktop; set ARKTSX_DEVICE_SIMULATE=1 "
                    "for the simulated backend");
        return DEVICE_ERROR_UNSUPPORTED;
    }
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        SensorSub& sub = s->subs[typeId];
        sub.active = true;
        sub.sampleIndex = 0;
        sub.nextDueMs = nowMs(); // first sample on the next tick
        int64_t intervalMs = 1000 / rateHz;
        sub.intervalMs = intervalMs < 100 ? 100 : intervalMs;
        if (!s->simRunning.exchange(true)) s->simThread = std::thread(simThreadLoop, s);
    }
    s->setError(DEVICE_OK, "");
    return DEVICE_OK;
#endif
}
KOALA_INTEROP_DIRECT_3(Sensor_StartSensor, KInt, KNativePointer, KInt, KInt)

KInt impl_Sensor_StopSensor(KVMContext /*vmContext*/, KNativePointer self, KInt typeId) {
    auto* s = reinterpret_cast<SensorState*>(self);
    if (!validSensorType(typeId)) {
        s->setError(DEVICE_ERROR_INVALID_PARAM, "unknown sensor type id");
        return DEVICE_ERROR_INVALID_PARAM;
    }
    const bool wasActive = deactivateType(s, (int)typeId);
#if defined(DEVICE_SENSOR_SIM_BACKEND)
    if (wasActive && !anySubActive(s)) {
        std::thread finished;
        {
            std::lock_guard<std::mutex> lock(s->mutex);
            s->simRunning.store(false);
            finished = std::move(s->simThread);
            s->simThread = std::thread();
        }
        if (finished.joinable()) finished.join();
    }
#else
    (void)wasActive;
#endif
    // Managed awaiters of this type must not hang on a stopped stream.
    wakeDoorbell(s);
    s->setError(DEVICE_OK, "");
    return DEVICE_OK;
}
KOALA_INTEROP_CTX_2(Sensor_StopSensor, KInt, KNativePointer, KInt)

KInt impl_Sensor_IsSensorActive(KNativePointer self, KInt typeId) {
    auto* s = reinterpret_cast<SensorState*>(self);
    if (!validSensorType(typeId)) return 0;
    std::lock_guard<std::mutex> lock(s->mutex);
    return s->subs[typeId].active ? 1 : 0;
}
KOALA_INTEROP_DIRECT_2(Sensor_IsSensorActive, KInt, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// waitForSensorEvent — doorbell deferred promise
// ---------------------------------------------------------------------------

KVMObjectHandle impl_Sensor_WaitForSensorEvent(KVMContext vmContext, KNativePointer self) {
    auto* s = reinterpret_cast<SensorState*>(self);
    KVMObjectHandle result = nullptr;

    // Supersede any previous waiter by waking it; the facade's post-wake
    // per-type poll keeps semantics honest. Native reject is unusable (see
    // wakeDoorbell).
    KVMDeferred* previous = s->waitDeferred.exchange(nullptr);
    if (previous) previous->resolve(previous, nullptr, 0);

    bool anyActive = false;
    bool anyFresh = false;
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        for (int t = 1; t < kSensorTypeCount; t++) {
            SensorSub& sub = s->subs[t];
            if (!sub.active) continue;
            anyActive = true;
            if (sub.currentVersion > sub.deliveredVersion) {
                anyFresh = true;
                sub.deliveredVersion = sub.currentVersion;
            }
        }
    }
    if (!anyActive || anyFresh) {
        auto deferred = CreateDeferred(vmContext, &result);
        deferred->resolve(deferred, nullptr, 0);
        return result;
    }

    auto deferred = CreateDeferred(vmContext, &result);
    s->waitDeferred.store(deferred);
    return result;
}
KOALA_INTEROP_CTX_1(Sensor_WaitForSensorEvent, KVMObjectHandle, KNativePointer)

void impl_Sensor_UnblockWaitForSensorEvent(KVMContext /*vmContext*/, KNativePointer self) {
    wakeDoorbell(reinterpret_cast<SensorState*>(self));
}
KOALA_INTEROP_CTX_V1(Sensor_UnblockWaitForSensorEvent, KNativePointer)

// ---------------------------------------------------------------------------
// Per-type last-sample accessors
// ---------------------------------------------------------------------------

KInt impl_Sensor_GetSensorVersion(KNativePointer self, KInt typeId) {
    auto* s = reinterpret_cast<SensorState*>(self);
    if (!validSensorType(typeId)) return 0;
    std::lock_guard<std::mutex> lock(s->mutex);
    return (KInt)s->subs[typeId].currentVersion;
}
KOALA_INTEROP_DIRECT_2(Sensor_GetSensorVersion, KInt, KNativePointer, KInt)

KInt impl_Sensor_GetSensorValueCount(KNativePointer self, KInt typeId) {
    auto* s = reinterpret_cast<SensorState*>(self);
    if (!validSensorType(typeId)) return 0;
    std::lock_guard<std::mutex> lock(s->mutex);
    return s->subs[typeId].valueCount;
}
KOALA_INTEROP_DIRECT_2(Sensor_GetSensorValueCount, KInt, KNativePointer, KInt)

KDouble impl_Sensor_GetSensorValue(KNativePointer self, KInt typeId, KInt index) {
    auto* s = reinterpret_cast<SensorState*>(self);
    if (!validSensorType(typeId) || index < 0 || index >= 8) return 0.0;
    std::lock_guard<std::mutex> lock(s->mutex);
    return s->subs[typeId].values[index];
}
KOALA_INTEROP_DIRECT_3(Sensor_GetSensorValue, KDouble, KNativePointer, KInt, KInt)

KLong impl_Sensor_GetSensorTimestamp(KNativePointer self, KInt typeId) {
    auto* s = reinterpret_cast<SensorState*>(self);
    if (!validSensorType(typeId)) return 0;
    std::lock_guard<std::mutex> lock(s->mutex);
    return (KLong)s->subs[typeId].timestampNs;
}
KOALA_INTEROP_DIRECT_2(Sensor_GetSensorTimestamp, KLong, KNativePointer, KInt)

KInt impl_Sensor_GetSensorAccuracy(KNativePointer self, KInt typeId) {
    auto* s = reinterpret_cast<SensorState*>(self);
    if (!validSensorType(typeId)) return -1;
    std::lock_guard<std::mutex> lock(s->mutex);
    return s->subs[typeId].accuracy;
}
KOALA_INTEROP_DIRECT_2(Sensor_GetSensorAccuracy, KInt, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// Diagnostics
// ---------------------------------------------------------------------------

KInt impl_Sensor_GetLastErrorCode(KNativePointer self) {
    return reinterpret_cast<SensorState*>(self)->lastError;
}
KOALA_INTEROP_DIRECT_1(Sensor_GetLastErrorCode, KInt, KNativePointer)

KStringPtr impl_Sensor_GetLastErrorText(KNativePointer self) {
    return makeString(reinterpret_cast<SensorState*>(self)->lastErrorText);
}
KOALA_INTEROP_1(Sensor_GetLastErrorText, KStringPtr, KNativePointer)
