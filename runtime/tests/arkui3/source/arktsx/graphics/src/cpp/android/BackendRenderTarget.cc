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

#define LOG_TAG "GraphicsAndroidBackendRenderTarget"

KNativePointer impl_BackendRenderTarget_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: BackendRenderTarget_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(BackendRenderTarget_GetFinalizer, KNativePointer)

KNativePointer impl_BackendRenderTarget_MakeGL(KInt width, KInt height, KInt sampleCnt, KInt stencilBits, KInt fbId, KInt fbFormat) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: BackendRenderTarget_MakeGL");
    return nullptr;
}
KOALA_INTEROP_DIRECT_6(BackendRenderTarget_MakeGL, KNativePointer, KInt, KInt, KInt, KInt, KInt, KInt)

KNativePointer impl_BackendRenderTarget_nMakeMetal(KInt width, KInt height, KNativePointer texturePtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: BackendRenderTarget_nMakeMetal");
    return nullptr;
}
KOALA_INTEROP_3(BackendRenderTarget_nMakeMetal, KNativePointer, KInt, KInt, KNativePointer)

KNativePointer impl_BackendRenderTarget_MakeDirect3D(KInt width, KInt height, KNativePointer texturePtr, KInt format, KInt sampleCnt, KInt levelCnt) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: BackendRenderTarget_MakeDirect3D");
    return nullptr;
}
KOALA_INTEROP_6(BackendRenderTarget_MakeDirect3D, KNativePointer, KInt, KInt, KNativePointer, KInt, KInt, KInt)
