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
#include <atomic>

// Platform media picker. V1 is a state-modeled stub on the real platforms:
// the OHOS photo picker is ArkTS-only (no C-API), and Android needs
// onActivityResult plumbing through the app shell — the next increment.
// The simulation backend (ARKTSX_DEVICE_SIMULATE=1) resolves immediately
// with a fixture path so pick-then-preview UI flows are testable.

namespace {

struct PickerState {
    std::atomic<bool> picking{false};
    std::atomic<KVMDeferred*> waitDeferred{nullptr};
    std::string pickedPath;
    std::mutex mutex; // guards pickedPath
};

void wakePickWaiters(PickerState* s) {
    KVMDeferred* toWake = s->waitDeferred.exchange(nullptr);
    if (toWake) toWake->resolve(toWake, nullptr, 0);
}

} // namespace

static KStringPtr makePickerString(const std::string& str) {
    return KStringPtr(str.c_str(), str.length(), true);
}

static void deletePicker(PickerState* s) {
    if (!s) return;
    wakePickWaiters(s);
    delete s;
}

KNativePointer impl_Picker_GetFinalizer() {
    return fnPtr<PickerState>(&deletePicker);
}
KOALA_INTEROP_DIRECT_0(Picker_GetFinalizer, KNativePointer)

KNativePointer impl_Picker_Create() {
    return reinterpret_cast<KNativePointer>(new PickerState());
}
KOALA_INTEROP_DIRECT_0(Picker_Create, KNativePointer)

KInt impl_Picker_IsSupported(KNativePointer self) {
    (void)self;
    return deviceSimulationEnabled() ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(Picker_IsSupported, KInt, KNativePointer)

KInt impl_Picker_PickPhoto(KNativePointer self) {
    auto* s = reinterpret_cast<PickerState*>(self);
    if (!s) return DEVICE_ERROR_INVALID_PARAM;
    if (s->picking.exchange(true)) return DEVICE_ERROR_NOT_ACTIVE;
    if (!deviceSimulationEnabled()) {
        s->picking.store(false);
        return DEVICE_ERROR_UNSUPPORTED;
    }
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        s->pickedPath = "/tmp/arktsx-sim-picked-photo.jpg";
    }
    s->picking.store(false);
    wakePickWaiters(s);
    return DEVICE_OK;
}
KOALA_INTEROP_DIRECT_1(Picker_PickPhoto, KInt, KNativePointer)

KInt impl_Picker_CancelPick(KNativePointer self) {
    auto* s = reinterpret_cast<PickerState*>(self);
    if (!s) return DEVICE_ERROR_INVALID_PARAM;
    s->picking.store(false);
    {
        std::lock_guard<std::mutex> lock(s->mutex);
        s->pickedPath.clear();
    }
    wakePickWaiters(s);
    return DEVICE_OK;
}
KOALA_INTEROP_DIRECT_1(Picker_CancelPick, KInt, KNativePointer)

KInt impl_Picker_IsPicking(KNativePointer self) {
    auto* s = reinterpret_cast<PickerState*>(self);
    return (s && s->picking.load()) ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(Picker_IsPicking, KInt, KNativePointer)

KVMObjectHandle impl_Picker_WaitForPhoto(KVMContext vmContext, KNativePointer self) {
    auto* s = reinterpret_cast<PickerState*>(self);
    KVMObjectHandle result = nullptr;
    KVMDeferred* previous = s->waitDeferred.exchange(nullptr);
    if (previous) previous->resolve(previous, nullptr, 0);
    auto deferred = CreateDeferred(vmContext, &result);
    deferred->resolve(deferred, nullptr, 0); // v1: picks complete synchronously
    return result;
}
KOALA_INTEROP_CTX_1(Picker_WaitForPhoto, KVMObjectHandle, KNativePointer)

void impl_Picker_UnblockWaitForPhoto(KNativePointer self) {
    auto* s = reinterpret_cast<PickerState*>(self);
    if (s) wakePickWaiters(s);
}
KOALA_INTEROP_DIRECT_V1(Picker_UnblockWaitForPhoto, KNativePointer)

KStringPtr impl_Picker_GetPickedPath(KNativePointer self) {
    auto* s = reinterpret_cast<PickerState*>(self);
    if (!s) return makePickerString("");
    std::lock_guard<std::mutex> lock(s->mutex);
    return makePickerString(s->pickedPath);
}
KOALA_INTEROP_1(Picker_GetPickedPath, KStringPtr, KNativePointer)

KStringPtr impl_Picker_GetLastErrorText(KNativePointer self) {
    (void)self;
    return makePickerString("");
}
KOALA_INTEROP_1(Picker_GetLastErrorText, KStringPtr, KNativePointer)
