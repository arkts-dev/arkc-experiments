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

#if defined(KOALA_ANDROID)
#include "android/DeviceJni.h"
#endif

static KStringPtr makeNfcString(const std::string& str) {
    return KStringPtr(str.c_str(), str.length(), true);
}

struct NfcState {
    std::mutex mutex;
    // Last discovered tag; guarded by mutex, versioned like LocationState so
    // waitForTag() resolves immediately for an undiscovered-yet tag.
    std::string technologies;
    std::string tagId;
    int hasNdef{0};
    std::string ndefText;
    uint64_t currentVersion{0};
    uint64_t deliveredVersion{0};
    std::atomic<bool> reading{false};
    int lastError{DEVICE_OK};
    std::string lastErrorText;
    std::atomic<KVMDeferred*> waitDeferred{nullptr};

    void setError(int code, const std::string& text) {
        lastError = code;
        lastErrorText = text;
    }
};

static void deliverTag(NfcState* s, const std::string& technologies, const std::string& tagId,
                       int hasNdef, const std::string& ndefText) {
    KVMDeferred* toResolve = nullptr;
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        s->technologies = technologies;
        s->tagId = tagId;
        s->hasNdef = hasNdef;
        s->ndefText = ndefText;
        s->currentVersion++;
        toResolve = s->waitDeferred.exchange(nullptr);
        // Latch on wake like deliverFix() in Location.cc: a tag that woke a
        // waiter is consumed and must not re-resolve the next waitForTag().
        if (toResolve) s->deliveredVersion = s->currentVersion;
    }
    if (toResolve) toResolve->resolve(toResolve, nullptr, 0);
}

// Wake (never reject) pending waiters — see wakeWaiters() in Location.cc;
// the facade re-checks isReading() after waking.
// Teardown barrier between the Android tag callback and the GC finalizer.
// The Kotlin bridge hands the callback a raw pointer (g_activeNfc), so a
// per-instance "tearing down" flag cannot close the race — a callback that
// already holds the pointer would read the flag from freed memory. The
// callback and deleteNfc serialize on this process-wide mutex (static
// storage: it outlives every state) and re-validate the receiver against
// g_activeNfc under it. Instance-scoped is impossible because JNI exports
// carry no receiver. Tags arrive at human cadence; the mutex cost is nil.
// Nobody acquires it while holding NfcState fields' mutex (deliverTag is
// leaf-level).
static std::mutex g_nfcTeardownMutex;

static void wakeTagWaiters(NfcState* s, const char* reason) {
    KVMDeferred* toWake = s->waitDeferred.exchange(nullptr);
    if (toWake) toWake->resolve(toWake, nullptr, 0);
    (void)reason;
}

// ---------------------------------------------------------------------------
// Android backend — DeviceBridge reader mode, events via RegisterNatives
// ---------------------------------------------------------------------------

#if defined(KOALA_ANDROID)

// The state the Android reader currently delivers to (see the
// g_nfcTeardownMutex comment in the finalizer section below).
static std::atomic<NfcState*> g_activeNfc{nullptr};

static void onAndroidTag(const char* technologies, const char* tagId, int hasNdef,
                         const char* ndefText) {
    NfcState* s = g_activeNfc.load();
    if (!s) return;
    // Teardown barrier: re-validate under the lock — deleteNfc clears
    // g_activeNfc before freeing the state, so a callback that loaded the
    // pointer just before must bail here instead of dereferencing freed
    // memory.
    std::lock_guard<std::mutex> guard(g_nfcTeardownMutex);
    if (g_activeNfc.load() != s) return;
    deliverTag(s, technologies ? technologies : "", tagId ? tagId : "",
               hasNdef ? 1 : 0, ndefText ? ndefText : "");
}

#endif

// ---------------------------------------------------------------------------
// Finalizer / create
// ---------------------------------------------------------------------------

static void deleteNfc(NfcState* s) {
    if (!s) return;
    // Hold the teardown barrier through stop+delete: an in-flight tag
    // callback has either completed or is blocked on the mutex and will
    // re-validate against the cleared g_activeNfc, returning without
    // touching the freed state. stopTagReading delivers on the main looper
    // thread, not the caller's, so this cannot self-deadlock.
    std::lock_guard<std::mutex> guard(g_nfcTeardownMutex);
#if defined(KOALA_ANDROID)
    // Only the active reader may stop the Kotlin reader mode — a stale
    // instance being finalized must not tear down a newer active reader.
    NfcState* expected = s;
    if (g_activeNfc.compare_exchange_strong(expected, nullptr)) {
        devicejni::stopTagReading();
    }
#endif
    wakeTagWaiters(s, "disposed");
    delete s;
}

KNativePointer impl_Nfc_GetFinalizer() {
    return fnPtr<NfcState>(&deleteNfc);
}
KOALA_INTEROP_DIRECT_0(Nfc_GetFinalizer, KNativePointer)

KNativePointer impl_Nfc_Create() {
#if defined(KOALA_ANDROID)
    devicejni::setTagCallback(&onAndroidTag);
#endif
    return reinterpret_cast<KNativePointer>(new NfcState());
}
KOALA_INTEROP_DIRECT_0(Nfc_Create, KNativePointer)

// ---------------------------------------------------------------------------
// Availability
// ---------------------------------------------------------------------------

KInt impl_Nfc_IsSupported(KNativePointer self) {
#if defined(KOALA_ANDROID)
    (void)self;
    return devicejni::isNfcSupported();
#else
    // No NFC NDK on OHOS (verified against the API 26 sysroot) and no
    // cross-platform probe that works reliably (sysfs /sys/class/nfc is not
    // guaranteed to exist even on devices with NFC). Report "unknown" —
    // the honest state — rather than guessing.
    (void)self;
    return deviceSimulationEnabled() ? 1 : -1;
#endif
}
KOALA_INTEROP_DIRECT_1(Nfc_IsSupported, KInt, KNativePointer)

KInt impl_Nfc_IsEnabled(KNativePointer self) {
#if defined(KOALA_ANDROID)
    (void)self;
    return devicejni::isNfcEnabled();
#else
    (void)self;
    return deviceSimulationEnabled() ? 1 : -1;
#endif
}
KOALA_INTEROP_DIRECT_1(Nfc_IsEnabled, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// startTagReading / stopTagReading / isReading
// ---------------------------------------------------------------------------

KInt impl_Nfc_StartTagReading(KNativePointer self) {
    auto* s = reinterpret_cast<NfcState*>(self);
    if (s->reading.load()) {
        s->setError(DEVICE_OK, "");
        return DEVICE_OK;
    }
#if defined(KOALA_ANDROID)
    if (!devicejni::available()) {
        s->setError(DEVICE_ERROR_SERVICE_UNAVAILABLE,
                    "no Android context (ForeignContext not provided)");
        return DEVICE_ERROR_SERVICE_UNAVAILABLE;
    }
    if (devicejni::isNfcSupported() == 0) {
        s->setError(DEVICE_ERROR_UNSUPPORTED, "no NFC hardware");
        return DEVICE_ERROR_UNSUPPORTED;
    }
    if (devicejni::isNfcEnabled() == 0) {
        s->setError(DEVICE_ERROR_DISABLED, "NFC radio is off");
        return DEVICE_ERROR_DISABLED;
    }
    if (!devicejni::startTagReading()) {
        s->setError(DEVICE_ERROR_PLATFORM, "enableReaderMode failed");
        return DEVICE_ERROR_PLATFORM;
    }
    s->reading.store(true);
    g_activeNfc.store(s);
    return DEVICE_OK;
#else
    if (!deviceSimulationEnabled()) {
        s->setError(DEVICE_ERROR_UNSUPPORTED,
                    "no NFC backend on this platform; set ARKTSX_DEVICE_SIMULATE=1 for the simulated backend");
        return DEVICE_ERROR_UNSUPPORTED;
    }
    s->reading.store(true);
    // Simulated tag: a virtual NDEF text tag, deterministic for tests.
    deliverTag(s, "NfcA,Ndef", "04A11234567890", 1, "https://arktsx.dev/nfc-sim");
    return DEVICE_OK;
#endif
}
KOALA_INTEROP_DIRECT_1(Nfc_StartTagReading, KInt, KNativePointer)

KInt impl_Nfc_StopTagReading(KVMContext /*vmContext*/, KNativePointer self) {
    auto* s = reinterpret_cast<NfcState*>(self);
    if (!s->reading.load()) {
        s->setError(DEVICE_OK, "");
        return DEVICE_OK;
    }
#if defined(KOALA_ANDROID)
    NfcState* expected = s;
    if (g_activeNfc.compare_exchange_strong(expected, nullptr)) {
        devicejni::stopTagReading();
    }
#endif
    s->reading.store(false);
    wakeTagWaiters(s, "stopped");
    s->setError(DEVICE_OK, "");
    return DEVICE_OK;
}
KOALA_INTEROP_CTX_1(Nfc_StopTagReading, KInt, KNativePointer)

KInt impl_Nfc_IsReading(KNativePointer self) {
    return reinterpret_cast<NfcState*>(self)->reading.load() ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(Nfc_IsReading, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// waitForTag — Deferred Promise
// ---------------------------------------------------------------------------

KVMObjectHandle impl_Nfc_WaitForTag(KVMContext vmContext, KNativePointer self) {
    auto* s = reinterpret_cast<NfcState*>(self);
    KVMObjectHandle result = nullptr;

    KVMDeferred* previous = s->waitDeferred.exchange(nullptr);
    if (previous) previous->resolve(previous, nullptr, 0);

    if (!s->reading.load()) {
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
KOALA_INTEROP_CTX_1(Nfc_WaitForTag, KVMObjectHandle, KNativePointer)

void impl_Nfc_UnblockWaitForTag(KVMContext /*vmContext*/, KNativePointer self) {
    wakeTagWaiters(reinterpret_cast<NfcState*>(self), "unblocked");
}
KOALA_INTEROP_CTX_V1(Nfc_UnblockWaitForTag, KNativePointer)

// ---------------------------------------------------------------------------
// Tag accessors
// ---------------------------------------------------------------------------

KStringPtr impl_Nfc_GetTagTechnologies(KNativePointer self) {
    auto* s = reinterpret_cast<NfcState*>(self);
    std::lock_guard<std::mutex> lock(s->mutex);
    return makeNfcString(s->technologies);
}
KOALA_INTEROP_1(Nfc_GetTagTechnologies, KStringPtr, KNativePointer)

KStringPtr impl_Nfc_GetTagId(KNativePointer self) {
    auto* s = reinterpret_cast<NfcState*>(self);
    std::lock_guard<std::mutex> lock(s->mutex);
    return makeNfcString(s->tagId);
}
KOALA_INTEROP_1(Nfc_GetTagId, KStringPtr, KNativePointer)

KInt impl_Nfc_HasNdef(KNativePointer self) {
    auto* s = reinterpret_cast<NfcState*>(self);
    std::lock_guard<std::mutex> lock(s->mutex);
    return s->hasNdef;
}
KOALA_INTEROP_DIRECT_1(Nfc_HasNdef, KInt, KNativePointer)

KStringPtr impl_Nfc_GetNdefText(KNativePointer self) {
    auto* s = reinterpret_cast<NfcState*>(self);
    std::lock_guard<std::mutex> lock(s->mutex);
    return makeNfcString(s->ndefText);
}
KOALA_INTEROP_1(Nfc_GetNdefText, KStringPtr, KNativePointer)

// ---------------------------------------------------------------------------
// Error accessors
// ---------------------------------------------------------------------------

KInt impl_Nfc_GetLastErrorCode(KNativePointer self) {
    return reinterpret_cast<NfcState*>(self)->lastError;
}
KOALA_INTEROP_DIRECT_1(Nfc_GetLastErrorCode, KInt, KNativePointer)

KStringPtr impl_Nfc_GetLastErrorText(KNativePointer self) {
    return makeNfcString(reinterpret_cast<NfcState*>(self)->lastErrorText);
}
KOALA_INTEROP_1(Nfc_GetLastErrorText, KStringPtr, KNativePointer)
