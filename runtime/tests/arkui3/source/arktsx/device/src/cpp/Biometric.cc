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

// Device-credential confirmation. V1 is deliberately a state-modeled stub on
// the real platforms: OHOS exposes no user_auth C-API to native code, and
// Android's prompt needs onActivityResult plumbing through the app shell
// (Arkui3Activity -> DeviceBridge), which is the next increment — the IDL,
// facade and doorbell machinery land now so the API surface is stable.
// The simulation backend (ARKTSX_DEVICE_SIMULATE=1) delivers the full flow
// with a settable outcome so payment-confirmation UIs are testable.

namespace {

// BiometricOutcome codes (lib/types.ets): keep in one place for the sim.
constexpr int kOutcomeSuccess = 0;
constexpr int kOutcomeCanceled = 2;
constexpr int kOutcomeUnsupported = 4;

struct BiometricState {
    std::atomic<bool> prompting{false};
    std::atomic<KVMDeferred*> waitDeferred{nullptr};
    int lastOutcome{kOutcomeCanceled};
    std::mutex mutex; // guards the outcome fields only
    int simOutcome{kOutcomeSuccess};
};

void wakePromptWaiters(BiometricState* s) {
    KVMDeferred* toWake = s->waitDeferred.exchange(nullptr);
    if (toWake) toWake->resolve(toWake, nullptr, 0);
}

} // namespace

static void deleteBiometric(BiometricState* s) {
    if (!s) return;
    wakePromptWaiters(s);
    delete s;
}

KNativePointer impl_Biometric_GetFinalizer() {
    return fnPtr<BiometricState>(&deleteBiometric);
}
KOALA_INTEROP_DIRECT_0(Biometric_GetFinalizer, KNativePointer)

KNativePointer impl_Biometric_Create() {
    return reinterpret_cast<KNativePointer>(new BiometricState());
}
KOALA_INTEROP_DIRECT_0(Biometric_Create, KNativePointer)

KInt impl_Biometric_IsSupported(KNativePointer self) {
    (void)self;
    // Real-platform prompts arrive with the shell activity-result bridge.
    return deviceSimulationEnabled() ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(Biometric_IsSupported, KInt, KNativePointer)

KInt impl_Biometric_IsEnrolled(KNativePointer self) {
    (void)self;
    return deviceSimulationEnabled() ? 1 : -1;
}
KOALA_INTEROP_DIRECT_1(Biometric_IsEnrolled, KInt, KNativePointer)

KInt impl_Biometric_Prompt(KNativePointer self, const KStringPtr& reason) {
    auto* s = reinterpret_cast<BiometricState*>(self);
    if (!s || reason.isNull()) return DEVICE_ERROR_INVALID_PARAM;
    if (s->prompting.exchange(true)) return DEVICE_ERROR_NOT_ACTIVE;
    if (!deviceSimulationEnabled()) {
        s->prompting.store(false);
        return DEVICE_ERROR_UNSUPPORTED;
    }
    // Sim: resolve immediately with the configured outcome so tests drive
    // every branch (success, cancel, lock-out) deterministically.
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        s->lastOutcome = s->simOutcome;
    }
    s->prompting.store(false);
    wakePromptWaiters(s);
    return DEVICE_OK;
}
KOALA_INTEROP_2(Biometric_Prompt, KInt, KNativePointer, KStringPtr)

KInt impl_Biometric_CancelPrompt(KNativePointer self) {
    auto* s = reinterpret_cast<BiometricState*>(self);
    if (!s) return DEVICE_ERROR_INVALID_PARAM;
    s->prompting.store(false);
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        s->lastOutcome = kOutcomeCanceled;
    }
    wakePromptWaiters(s);
    return DEVICE_OK;
}
KOALA_INTEROP_DIRECT_1(Biometric_CancelPrompt, KInt, KNativePointer)

KInt impl_Biometric_IsPrompting(KNativePointer self) {
    auto* s = reinterpret_cast<BiometricState*>(self);
    return (s && s->prompting.load()) ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(Biometric_IsPrompting, KInt, KNativePointer)

KInt impl_Biometric_GetLastOutcome(KNativePointer self) {
    auto* s = reinterpret_cast<BiometricState*>(self);
    if (!s) return kOutcomeUnsupported;
    std::lock_guard<std::mutex> lock(s->mutex);
    return s->lastOutcome;
}
KOALA_INTEROP_DIRECT_1(Biometric_GetLastOutcome, KInt, KNativePointer)

KVMObjectHandle impl_Biometric_WaitForPrompt(KVMContext vmContext, KNativePointer self) {
    auto* s = reinterpret_cast<BiometricState*>(self);
    KVMObjectHandle result = nullptr;
    // Supersede any previous waiter, mirroring the Location doorbell.
    KVMDeferred* previous = s->waitDeferred.exchange(nullptr);
    if (previous) previous->resolve(previous, nullptr, 0);
    auto deferred = CreateDeferred(vmContext, &result);
    deferred->resolve(deferred, nullptr, 0); // v1: prompts complete synchronously
    return result;
}
KOALA_INTEROP_CTX_1(Biometric_WaitForPrompt, KVMObjectHandle, KNativePointer)

void impl_Biometric_UnblockWaitForPrompt(KNativePointer self) {
    auto* s = reinterpret_cast<BiometricState*>(self);
    if (s) wakePromptWaiters(s);
}
KOALA_INTEROP_DIRECT_V1(Biometric_UnblockWaitForPrompt, KNativePointer)

KStringPtr impl_Biometric_GetLastErrorText(KNativePointer self) {
    (void)self;
    return KStringPtr("", 0, true);
}
KOALA_INTEROP_1(Biometric_GetLastErrorText, KStringPtr, KNativePointer)

void impl_Biometric_SetSimOutcome(KNativePointer self, KInt outcome) {
    auto* s = reinterpret_cast<BiometricState*>(self);
    if (!s) return;
    std::lock_guard<std::mutex> lock(s->mutex);
    s->simOutcome = static_cast<int>(outcome);
}
KOALA_INTEROP_DIRECT_V2(Biometric_SetSimOutcome, KNativePointer, KInt)
