/*
 * Copyright (c) 2022-2023 Huawei Device Co., Ltd.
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

#include <algorithm>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "android-interop.h"
#include "graphics-interop-utils.h"

namespace graphics {

    namespace Rect {
        void copyToInterop(const KFloat rect[4], KFloat* ltrb) {
            if (ltrb != nullptr) {
                ltrb[0] = rect[0];
                ltrb[1] = rect[1];
                ltrb[2] = rect[2];
                ltrb[3] = rect[3];
            }
        }
    }

    namespace Point {
        void copyToInterop(const KFloat point[2], KFloat* xy) {
            if (xy != nullptr) {
                xy[0] = point[0];
                xy[1] = point[1];
            }
        }
    }
}

void TODO(const char* message) {
    printf("TODO: %s\n", message);
    fflush(stdout);
    abort();
}

void SKOALA_ASSERT(bool condition, const char* message){
    if (!condition) {
        printf("ASSERTION FAILED: %s\n", message);
        fflush(stdout);
        abort();
    }
}

std::unique_ptr<KFloat[]> graphicsMatrix(KFloat* matrixArray) {
    if (matrixArray == nullptr)
        return std::unique_ptr<KFloat[]>(nullptr);
    else {
        std::unique_ptr<KFloat[]> ptr = std::make_unique<KFloat[]>(9);
        memcpy(ptr.get(), matrixArray, 9 * sizeof(KFloat));
        return ptr;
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
    disposeCallbackImpl(cb);
}

KBoolean callBooleanCallback(KNativePointer cb) {
    return callBooleanCallbackImpl(cb);
}

KInt callIntCallback(KNativePointer cb) {
    return callIntCallbackImpl(cb);
}

KNativePointer callNativePointerCallback(KNativePointer cb) {
    return callNativePointerCallbackImpl(cb);
}

void callVoidCallback(KNativePointer cb) {
    return callVoidCallbackImpl(cb);
}

KNativePointer impl_getInteropProfile() {
#if KOALA_INTEROP_PROFILER
    return new std::string(InteropProfiler::instance()->report());
#else
    return nullptr;
#endif
}
KOALA_INTEROP_0(getInteropProfile, KNativePointer)

void impl_resetInteropProfile() {
#if KOALA_INTEROP_PROFILER
    InteropProfiler::instance()->reset();
#endif
}
KOALA_INTEROP_V0(resetInteropProfile)
