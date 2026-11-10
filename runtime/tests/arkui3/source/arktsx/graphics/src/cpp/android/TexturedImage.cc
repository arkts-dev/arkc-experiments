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

#define LOG_TAG "GraphicsAndroidTexturedImage"

KNativePointer impl_TexturedImage_MakeNativeGLRenderer(KInt width, KInt height, KNativePointer contextPtr, KNativePointer windowPtr, KNativePointer nativeRendererPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TexturedImage_MakeNativeGLRenderer");
    return nullptr;
}
KOALA_INTEROP_5(TexturedImage_MakeNativeGLRenderer, KNativePointer, KInt, KInt, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_TexturedImage_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TexturedImage_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(TexturedImage_GetFinalizer, KNativePointer)

KInt impl_TexturedImage_GetWidth(KNativePointer ptr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TexturedImage_GetWidth");
    return 0;
}
KOALA_INTEROP_DIRECT_1(TexturedImage_GetWidth, KInt, KNativePointer)

KInt impl_TexturedImage_GetHeight(KNativePointer ptr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TexturedImage_GetHeight");
    return 0;
}
KOALA_INTEROP_DIRECT_1(TexturedImage_GetHeight, KInt, KNativePointer)

KNativePointer impl_TexturedImage_GetContext(KNativePointer ptr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TexturedImage_GetContext");
    return nullptr;
}
KOALA_INTEROP_1(TexturedImage_GetContext, KNativePointer, KNativePointer)

KNativePointer impl_TexturedImage_MakeImage(KNativePointer ptr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TexturedImage_MakeImage");
    return nullptr;
}
KOALA_INTEROP_1(TexturedImage_MakeImage, KNativePointer, KNativePointer)

void impl_TexturedImage_Draw(KNativePointer ptr, KFloat x, KFloat y) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TexturedImage_Draw");
}
KOALA_INTEROP_DIRECT_V3(TexturedImage_Draw, KNativePointer, KFloat, KFloat)

void impl_TexturedImage_DrawRect(KNativePointer ptr, KFloat left, KFloat top, KFloat right, KFloat bottom) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TexturedImage_DrawRect");
}
KOALA_INTEROP_V5(TexturedImage_DrawRect, KNativePointer, KFloat, KFloat, KFloat, KFloat)
