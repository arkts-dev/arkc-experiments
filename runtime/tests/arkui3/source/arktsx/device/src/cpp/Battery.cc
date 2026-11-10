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

#include <string>
#include <mutex>
#include <atomic>

#if defined(KOALA_ANDROID)
#include "android/DeviceJni.h"
#endif

// Battery and charging state (see Battery.idl for the platform map).
// OHOS reads the ohbattery_info getters; its C-API has no change callback,
// so watching is Android-only for now (state-modeled, not an exception).

#if defined(KOALA_OHOS)
#include "BasicServicesKit/ohbattery_info.h"
#define HAS_OHOS_BATTERY 1
#else
#define HAS_OHOS_BATTERY 0
#endif

namespace {

struct BatteryState {
    std::mutex mutex;
    std::atomic<KVMDeferred*> waitDeferred{nullptr};
    std::atomic<bool> watching{false};
    std::string lastError;
};

// Teardown barrier, same class as the other event peers.
std::mutex g_batteryTeardownMutex;
std::atomic<BatteryState*> g_activeBattery{nullptr};

void deliverBatteryChange(BatteryState* s) {
    KVMDeferred* toResolve = s->waitDeferred.exchange(nullptr);
    if (toResolve) toResolve->resolve(toResolve, nullptr, 0);
}

void setBatteryError(BatteryState* s, const std::string& text) {
    std::lock_guard<std::mutex> lock(s->mutex);
    s->lastError = text;
}

} // namespace

#if defined(KOALA_ANDROID)
// DeviceBridge delivers on the main looper; re-validate under the barrier.
void devicejni::devicejni_onBatteryChanged() {
    std::lock_guard<std::mutex> guard(g_batteryTeardownMutex);
    BatteryState* s = g_activeBattery.load();
    if (s && s->watching.load()) deliverBatteryChange(s);
}
#endif

static void deleteBattery(BatteryState* s) {
    if (!s) return;
    std::lock_guard<std::mutex> guard(g_batteryTeardownMutex);
    g_activeBattery.store(nullptr);
#if defined(KOALA_ANDROID)
    if (s->watching.load()) devicejni::stopBatteryWatch();
#endif
    deliverBatteryChange(s);
    delete s;
}

KNativePointer impl_Battery_GetFinalizer() {
    return fnPtr<BatteryState>(&deleteBattery);
}
KOALA_INTEROP_DIRECT_0(Battery_GetFinalizer, KNativePointer)

KNativePointer impl_Battery_Create() {
    return reinterpret_cast<KNativePointer>(new BatteryState());
}
KOALA_INTEROP_DIRECT_0(Battery_Create, KNativePointer)

KInt impl_Battery_GetLevel(KNativePointer self) {
    (void)self;
#if defined(KOALA_OHOS) && HAS_OHOS_BATTERY
    return OH_BatteryInfo_GetCapacity();
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) return -1;
    return devicejni::getBatteryLevel();
#else
    return deviceSimulationEnabled() ? 80 : -1;
#endif
}
KOALA_INTEROP_DIRECT_1(Battery_GetLevel, KInt, KNativePointer)

KInt impl_Battery_IsCharging(KNativePointer self) {
    (void)self;
#if defined(KOALA_OHOS) && HAS_OHOS_BATTERY
    // PluggedType NONE == 0 in BatteryInfo_BatteryPluggedType; any other
    // value means an external source feeds the device.
    return OH_BatteryInfo_GetPluggedType() != 0 ? 1 : 0;
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) return -1;
    return devicejni::isBatteryCharging();
#else
    return deviceSimulationEnabled() ? 1 : -1;
#endif
}
KOALA_INTEROP_DIRECT_1(Battery_IsCharging, KInt, KNativePointer)

KInt impl_Battery_GetChargingType(KNativePointer self) {
    (void)self;
#if defined(KOALA_OHOS) && HAS_OHOS_BATTERY
    switch (OH_BatteryInfo_GetPluggedType()) {
        case 1: return 1; // USB
        case 2: return 1; // AC — both wired
        case 3: return 2; // wireless
        default: return 0;
    }
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) return 3;
    return devicejni::getBatteryChargingType();
#else
    return deviceSimulationEnabled() ? 1 : 3;
#endif
}
KOALA_INTEROP_DIRECT_1(Battery_GetChargingType, KInt, KNativePointer)

KInt impl_Battery_IsPowerSaver(KNativePointer self) {
    (void)self;
#if defined(KOALA_ANDROID)
    if (!devicejni::available()) return -1;
    return devicejni::isPowerSaver();
#else
    // No power-saver C-API on OHOS; unknown rather than a guess.
    return -1;
#endif
}
KOALA_INTEROP_DIRECT_1(Battery_IsPowerSaver, KInt, KNativePointer)

KInt impl_Battery_SupportsChangeEvents(KNativePointer self) {
    (void)self;
#if defined(KOALA_ANDROID)
    return 1;
#else
    return 0;
#endif
}
KOALA_INTEROP_DIRECT_1(Battery_SupportsChangeEvents, KInt, KNativePointer)

KInt impl_Battery_StartWatching(KNativePointer self) {
    auto* s = reinterpret_cast<BatteryState*>(self);
    if (!s) return DEVICE_ERROR_INVALID_PARAM;
    if (s->watching.load()) return DEVICE_OK;
#if defined(KOALA_ANDROID)
    if (!devicejni::available()) return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    {
        std::lock_guard<std::mutex> guard(g_batteryTeardownMutex);
        if (!devicejni::startBatteryWatch()) {
            setBatteryError(s, "battery broadcast registration failed");
            return DEVICE_ERROR_SERVICE_UNAVAILABLE;
        }
        g_activeBattery.store(s);
    }
    s->watching.store(true);
    return DEVICE_OK;
#else
    setBatteryError(s, "no battery change signal on this platform");
    return DEVICE_ERROR_UNSUPPORTED;
#endif
}
KOALA_INTEROP_DIRECT_1(Battery_StartWatching, KInt, KNativePointer)

KInt impl_Battery_StopWatching(KNativePointer self) {
    auto* s = reinterpret_cast<BatteryState*>(self);
    if (!s) return DEVICE_ERROR_INVALID_PARAM;
    if (!s->watching.exchange(false)) return DEVICE_OK;
#if defined(KOALA_ANDROID)
    std::lock_guard<std::mutex> guard(g_batteryTeardownMutex);
    g_activeBattery.store(nullptr);
    devicejni::stopBatteryWatch();
#endif
    deliverBatteryChange(s);
    return DEVICE_OK;
}
KOALA_INTEROP_DIRECT_1(Battery_StopWatching, KInt, KNativePointer)

KInt impl_Battery_IsWatching(KNativePointer self) {
    auto* s = reinterpret_cast<BatteryState*>(self);
    return (s && s->watching.load()) ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(Battery_IsWatching, KInt, KNativePointer)

KVMObjectHandle impl_Battery_WaitForChange(KVMContext vmContext, KNativePointer self) {
    auto* s = reinterpret_cast<BatteryState*>(self);
    KVMObjectHandle result = nullptr;
    KVMDeferred* previous = s->waitDeferred.exchange(nullptr);
    if (previous) previous->resolve(previous, nullptr, 0);
    auto deferred = CreateDeferred(vmContext, &result);
    s->waitDeferred.store(deferred);
    return result;
}
KOALA_INTEROP_CTX_1(Battery_WaitForChange, KVMObjectHandle, KNativePointer)

void impl_Battery_UnblockWaitForChange(KNativePointer self) {
    auto* s = reinterpret_cast<BatteryState*>(self);
    if (s) deliverBatteryChange(s);
}
KOALA_INTEROP_DIRECT_V1(Battery_UnblockWaitForChange, KNativePointer)

KStringPtr impl_Battery_GetLastErrorText(KNativePointer self) {
    auto* s = reinterpret_cast<BatteryState*>(self);
    if (!s) return KStringPtr("", 0, true);
    std::lock_guard<std::mutex> lock(s->mutex);
    return KStringPtr(s->lastError.c_str(), s->lastError.length(), true);
}
KOALA_INTEROP_1(Battery_GetLastErrorText, KStringPtr, KNativePointer)
