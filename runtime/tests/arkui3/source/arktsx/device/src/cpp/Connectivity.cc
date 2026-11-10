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

// Network connectivity state (see Connectivity.idl for the platform map).
// The doorbell follows the Location deferred-promise pattern: native resolves
// waitForChange() on every transition; the managed side re-reads getters.

#if defined(KOALA_OHOS)
#include "network/netmanager/net_connection.h"
#define HAS_OHOS_NETCONN 1
#else
#define HAS_OHOS_NETCONN 0
#endif

namespace {

struct ConnectivityState {
    std::mutex mutex;
    std::atomic<KVMDeferred*> waitDeferred{nullptr};
    std::atomic<bool> watching{false};
    std::string lastError;
#if defined(KOALA_OHOS) && HAS_OHOS_NETCONN
    uint32_t callbackId{0};
    bool callbackRegistered{false};
#endif
};

// Teardown barrier, same class as Location/Nfc/Sensor: the OS callback
// reaches the state through g_activeConnectivity, so callbacks and the
// finalizer serialize on a process-wide mutex and re-validate under it.
std::mutex g_connectivityTeardownMutex;
std::atomic<ConnectivityState*> g_activeConnectivity{nullptr};

void deliverChange(ConnectivityState* s) {
    KVMDeferred* toResolve = s->waitDeferred.exchange(nullptr);
    if (toResolve) toResolve->resolve(toResolve, nullptr, 0);
}

void setConnectivityError(ConnectivityState* s, const std::string& text) {
    std::lock_guard<std::mutex> lock(s->mutex);
    s->lastError = text;
}

} // namespace

#if defined(KOALA_OHOS) && HAS_OHOS_NETCONN

// The netconn callback fires on the netmanager thread with no receiver —
// route through the active-state pointer under the teardown barrier.
static void onNetAvailable(NetConn_NetHandle* handle) {
    (void)handle;
    std::lock_guard<std::mutex> guard(g_connectivityTeardownMutex);
    ConnectivityState* s = g_activeConnectivity.load();
    if (s && s->watching.load()) deliverChange(s);
}

static void onNetUnavailable(void) {
    std::lock_guard<std::mutex> guard(g_connectivityTeardownMutex);
    ConnectivityState* s = g_activeConnectivity.load();
    if (s && s->watching.load()) deliverChange(s);
}

static NetConn_NetConnCallback g_netConnCallback = {
    .onNetworkAvailable = onNetAvailable,
    .onNetCapabilitiesChange = [](NetConn_NetHandle *netHandle, NetConn_NetCapabilities *netCapabilities) {},
    .onConnetionProperties = [](NetConn_NetHandle *netHandle, NetConn_ConnectionProperties *connConnetionProperties) {},
    .onNetLost = [](NetConn_NetHandle *netHandle) {},
    .onNetUnavailable = onNetUnavailable,
    .onNetBlockStatusChange = [](NetConn_NetHandle *netHandle, bool blocked) {}
};

#endif // KOALA_OHOS && HAS_OHOS_NETCONN

#if defined(KOALA_ANDROID)
// Entry point for DeviceJni's nativeOnConnectivityChanged export: the Kotlin
// NetworkCallback fires on the main looper with no receiver, so re-validate
// under the teardown barrier before touching the state.
void devicejni::devicejni_onConnectivityChanged() {
    std::lock_guard<std::mutex> guard(g_connectivityTeardownMutex);
    ConnectivityState* s = g_activeConnectivity.load();
    if (s && s->watching.load()) deliverChange(s);
}
#endif

static void deleteConnectivity(ConnectivityState* s) {
    if (!s) return;
    std::lock_guard<std::mutex> guard(g_connectivityTeardownMutex);
    g_activeConnectivity.store(nullptr);
#if defined(KOALA_OHOS) && HAS_OHOS_NETCONN
    if (s->callbackRegistered) OH_NetConn_UnregisterNetConnCallback(s->callbackId);
#endif
#if defined(KOALA_ANDROID)
    if (s->watching.load()) devicejni::stopConnectivityWatch();
#endif
    deliverChange(s);
    delete s;
}

KNativePointer impl_Connectivity_GetFinalizer() {
    return fnPtr<ConnectivityState>(&deleteConnectivity);
}
KOALA_INTEROP_DIRECT_0(Connectivity_GetFinalizer, KNativePointer)

KNativePointer impl_Connectivity_Create() {
    return reinterpret_cast<KNativePointer>(new ConnectivityState());
}
KOALA_INTEROP_DIRECT_0(Connectivity_Create, KNativePointer)

#if defined(KOALA_OHOS) && HAS_OHOS_NETCONN
static int readOhosType(ConnectivityState* s) {
    NetConn_NetHandle handle;
    if (OH_NetConn_GetDefaultNet(&handle) != 0) return 0; // none
    NetConn_NetCapabilities caps;
    if (OH_NetConn_GetNetCapabilities(&handle, &caps) != 0) return 4; // unknown
    for (int i = 0; i < caps.bearerTypesSize; i++) {
        switch (caps.bearerTypes[i]) {
            case NETCONN_BEARER_WIFI: return 1;
            case NETCONN_BEARER_CELLULAR: return 2;
            default: break;
        }
    }
    return 4;
}
#endif

KInt impl_Connectivity_GetConnectionType(KNativePointer self) {
    auto* s = reinterpret_cast<ConnectivityState*>(self);
    if (!s) return 4;
#if defined(KOALA_OHOS) && HAS_OHOS_NETCONN
    return readOhosType(s);
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) return 4;
    return devicejni::getConnectivityType();
#else
    return deviceSimulationEnabled() ? 1 : 4; // sim: unmetered wifi
#endif
}
KOALA_INTEROP_DIRECT_1(Connectivity_GetConnectionType, KInt, KNativePointer)

KInt impl_Connectivity_IsMetered(KNativePointer self) {
    auto* s = reinterpret_cast<ConnectivityState*>(self);
    if (!s) return -1;
#if defined(KOALA_OHOS) && HAS_OHOS_NETCONN
    int32_t metered = 0;
    if (OH_NetConn_IsDefaultNetMetered(&metered) != 0) return -1;
    return metered;
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) return -1;
    return devicejni::isConnectivityMetered();
#else
    return deviceSimulationEnabled() ? 0 : -1;
#endif
}
KOALA_INTEROP_DIRECT_1(Connectivity_IsMetered, KInt, KNativePointer)

KInt impl_Connectivity_IsOnline(KNativePointer self) {
    auto* s = reinterpret_cast<ConnectivityState*>(self);
    if (!s) return 0;
#if defined(KOALA_OHOS) && HAS_OHOS_NETCONN
    int32_t has = 0;
    return (OH_NetConn_HasDefaultNet(&has) == 0 && has) ? 1 : 0;
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) return 0;
    return devicejni::getConnectivityType() != 0 ? 1 : 0;
#else
    return deviceSimulationEnabled() ? 1 : 0;
#endif
}
KOALA_INTEROP_DIRECT_1(Connectivity_IsOnline, KInt, KNativePointer)

KInt impl_Connectivity_SupportsChangeEvents(KNativePointer self) {
    (void)self;
#if defined(KOALA_OHOS) && HAS_OHOS_NETCONN
    return 1;
#elif defined(KOALA_ANDROID)
    return 1;
#else
    return deviceSimulationEnabled() ? 0 : 0;
#endif
}
KOALA_INTEROP_DIRECT_1(Connectivity_SupportsChangeEvents, KInt, KNativePointer)

KInt impl_Connectivity_StartWatching(KNativePointer self) {
    auto* s = reinterpret_cast<ConnectivityState*>(self);
    if (!s) return DEVICE_ERROR_INVALID_PARAM;
    if (s->watching.load()) return DEVICE_OK; // idempotent
#if defined(KOALA_OHOS) && HAS_OHOS_NETCONN
    std::lock_guard<std::mutex> guard(g_connectivityTeardownMutex);
    uint32_t id = 0;
    if (OH_NetConn_RegisterNetConnCallback(nullptr, &g_netConnCallback, 0, &id) != 0) {
        setConnectivityError(s, "netconn RegisterNetConnCallback failed");
        return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    }
    s->callbackId = id;
    s->callbackRegistered = true;
    g_activeConnectivity.store(s);
    s->watching.store(true);
    return DEVICE_OK;
#elif defined(KOALA_ANDROID)
    if (!devicejni::available()) return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    if (!devicejni::startConnectivityWatch()) {
        setConnectivityError(s, "NetworkCallback registration failed");
        return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    }
    g_activeConnectivity.store(s);
    s->watching.store(true);
    return DEVICE_OK;
#else
    setConnectivityError(s, "no connectivity backend on this platform");
    return DEVICE_ERROR_UNSUPPORTED;
#endif
}
KOALA_INTEROP_DIRECT_1(Connectivity_StartWatching, KInt, KNativePointer)

KInt impl_Connectivity_StopWatching(KNativePointer self) {
    auto* s = reinterpret_cast<ConnectivityState*>(self);
    if (!s) return DEVICE_ERROR_INVALID_PARAM;
    if (!s->watching.exchange(false)) return DEVICE_OK;
#if defined(KOALA_OHOS) && HAS_OHOS_NETCONN
    std::lock_guard<std::mutex> guard(g_connectivityTeardownMutex);
    g_activeConnectivity.store(nullptr);
    if (s->callbackRegistered) {
        OH_NetConn_UnregisterNetConnCallback(s->callbackId);
        s->callbackRegistered = false;
    }
#elif defined(KOALA_ANDROID)
    std::lock_guard<std::mutex> guard(g_connectivityTeardownMutex);
    g_activeConnectivity.store(nullptr);
    devicejni::stopConnectivityWatch();
#endif
    // Managed awaiters must not hang on a stopped watch.
    deliverChange(s);
    return DEVICE_OK;
}
KOALA_INTEROP_DIRECT_1(Connectivity_StopWatching, KInt, KNativePointer)

KInt impl_Connectivity_IsWatching(KNativePointer self) {
    auto* s = reinterpret_cast<ConnectivityState*>(self);
    return (s && s->watching.load()) ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(Connectivity_IsWatching, KInt, KNativePointer)

KVMObjectHandle impl_Connectivity_WaitForChange(KVMContext vmContext, KNativePointer self) {
    auto* s = reinterpret_cast<ConnectivityState*>(self);
    KVMObjectHandle result = nullptr;
    KVMDeferred* previous = s->waitDeferred.exchange(nullptr);
    if (previous) previous->resolve(previous, nullptr, 0);
    auto deferred = CreateDeferred(vmContext, &result);
    s->waitDeferred.store(deferred);
    return result;
}
KOALA_INTEROP_CTX_1(Connectivity_WaitForChange, KVMObjectHandle, KNativePointer)

void impl_Connectivity_UnblockWaitForChange(KNativePointer self) {
    auto* s = reinterpret_cast<ConnectivityState*>(self);
    if (s) deliverChange(s);
}
KOALA_INTEROP_DIRECT_V1(Connectivity_UnblockWaitForChange, KNativePointer)

KStringPtr impl_Connectivity_GetLastErrorText(KNativePointer self) {
    auto* s = reinterpret_cast<ConnectivityState*>(self);
    if (!s) return KStringPtr("", 0, true);
    std::lock_guard<std::mutex> lock(s->mutex);
    return KStringPtr(s->lastError.c_str(), s->lastError.length(), true);
}
KOALA_INTEROP_1(Connectivity_GetLastErrorText, KStringPtr, KNativePointer)
