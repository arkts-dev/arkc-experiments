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

#include "rosen-interop.h"

#include <stdio.h>
#include <stdlib.h>

void TODO(const char* message) {
    printf("TODO: %s\n", message);
    fflush(stdout);
    abort();
}

void SKOALA_ASSERT(bool condition, const char* message) {
    if (!condition) {
        printf("ASSERTION FAILED: %s\n", message);
        fflush(stdout);
        abort();
    }
}

// Callback support

thread_local InteropVMContext RedrawerPeerBase::vmContext = nullptr;

static GraphicsDisposeCallback disposeCallbackImpl = nullptr;
static GraphicsCallBooleanCallback callBooleanCallbackImpl = nullptr;
static GraphicsCallVoidCallback callVoidCallbackImpl = nullptr;
static GraphicsCallIntCallback callIntCallbackImpl = nullptr;
static GraphicsCallNativePointerCallback callNativePointerCallbackImpl = nullptr;

void initCallbacks(GraphicsCallBooleanCallback callBoolean, GraphicsCallIntCallback callInt, GraphicsCallNativePointerCallback callNativePointer, GraphicsCallVoidCallback callVoid, GraphicsDisposeCallback dispose) {
    callBooleanCallbackImpl = callBoolean;
    callIntCallbackImpl = callInt;
    callNativePointerCallbackImpl = callNativePointer;
    callVoidCallbackImpl = callVoid;
    disposeCallbackImpl = dispose;
}

void impl_initCallbacks(KNativePointer callBoolean, KNativePointer callInt, KNativePointer callNativePointer, KNativePointer callVoid, KNativePointer dispose) {
    callBooleanCallbackImpl = reinterpret_cast<GraphicsCallBooleanCallback>(callBoolean);
    callIntCallbackImpl = reinterpret_cast<GraphicsCallIntCallback>(callInt);
    callNativePointerCallbackImpl = reinterpret_cast<GraphicsCallNativePointerCallback>(callNativePointer);
    callVoidCallbackImpl = reinterpret_cast<GraphicsCallVoidCallback>(callVoid);
    disposeCallbackImpl = reinterpret_cast<GraphicsDisposeCallback>(dispose);
}
KOALA_INTEROP_V5(initCallbacks, KNativePointer, KNativePointer, KNativePointer, KNativePointer, KNativePointer)

void disposeCallback(KNativePointer cb) {
    if (disposeCallbackImpl) disposeCallbackImpl(cb);
}

KBoolean callBooleanCallback(KNativePointer cb) {
    return callBooleanCallbackImpl ? callBooleanCallbackImpl(cb) : false;
}

KInt callIntCallback(KNativePointer cb) {
    return callIntCallbackImpl ? callIntCallbackImpl(cb) : 0;
}

KNativePointer callNativePointerCallback(KNativePointer cb) {
    return callNativePointerCallbackImpl ? callNativePointerCallbackImpl(cb) : nullptr;
}

void callVoidCallback(KNativePointer cb) {
    if (callVoidCallbackImpl) callVoidCallbackImpl(cb);
}

KNativePointer impl_getInteropProfile() {
    // Rosen does not support interop profiling
    return nullptr;
}
KOALA_INTEROP_0(getInteropProfile, KNativePointer)

void impl_resetInteropProfile() {
    // No-op for Rosen
}
KOALA_INTEROP_V0(resetInteropProfile)
