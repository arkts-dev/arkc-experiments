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

#include "bridges.h"
#include "common-interop.h"
#include <android/log.h>

#define LOG_TAG "GraphicsAndroidDirectContext"

KNativePointer impl_DirectContext_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: DirectContext_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(DirectContext_GetFinalizer, KNativePointer)

KNativePointer impl_DirectContext_MakeGL() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: DirectContext_MakeGL");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(DirectContext_MakeGL, KNativePointer)

KNativePointer impl_DirectContext_MakeGLWithInterface(KNativePointer glPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: DirectContext_MakeGLWithInterface");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(DirectContext_MakeGLWithInterface, KNativePointer, KNativePointer)

KNativePointer impl_DirectContext_MakeDirect3D(KNativePointer adapterPtr, KNativePointer devicePtr, KNativePointer queuePtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: DirectContext_MakeDirect3D");
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(DirectContext_MakeDirect3D, KNativePointer, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_DirectContext_MakeMock() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: DirectContext_MakeMock");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(DirectContext_MakeMock, KNativePointer)

void impl_DirectContext_Flush(KNativePointer contextPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: DirectContext_Flush");
}
KOALA_INTEROP_DIRECT_V1(DirectContext_Flush, KNativePointer)

void impl_DirectContext_Submit(KNativePointer contextPtr, KBoolean syncCpu) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: DirectContext_Submit");
}
KOALA_INTEROP_DIRECT_V2(DirectContext_Submit, KNativePointer, KBoolean)

void impl_DirectContext_Reset(KNativePointer contextPtr, KInt flags) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: DirectContext_Reset");
}
KOALA_INTEROP_DIRECT_V2(DirectContext_Reset, KNativePointer, KInt)

void impl_DirectContext_Abandon(KNativePointer contextPtr, KInt flags) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: DirectContext_Abandon");
}
KOALA_INTEROP_DIRECT_V2(DirectContext_Abandon, KNativePointer, KInt)
