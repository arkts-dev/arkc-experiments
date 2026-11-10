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

#define LOG_TAG "GraphicsAndroidShader"

KNativePointer impl_Shader_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(Shader_GetFinalizer, KNativePointer)

KNativePointer impl_Shader_MakeWithColorFilter(KNativePointer shaderPtr, KNativePointer filterPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeWithColorFilter");
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(Shader_MakeWithColorFilter, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_Shader_MakeLinearGradient(KFloat x0, KFloat y0, KFloat x1, KFloat y1, KInteropBuffer colorsArray, KInteropBuffer posArray, KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeLinearGradient");
    return nullptr;
}
KOALA_INTEROP_9(Shader_MakeLinearGradient, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInteropBuffer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeLinearGradientCS(KFloat x0, KFloat y0, KFloat x1, KFloat y1, KFloat* colorsArray, KNativePointer colorSpacePtr, KInteropBuffer posArray, KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeLinearGradientCS");
    return nullptr;
}
KOALA_INTEROP_10(Shader_MakeLinearGradientCS, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat*, KNativePointer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeRadialGradient(KFloat x, KFloat y, KFloat r, KInteropBuffer colorsArray, KInteropBuffer posArray, KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeRadialGradient");
    return nullptr;
}
KOALA_INTEROP_8(Shader_MakeRadialGradient, KNativePointer, KFloat, KFloat, KFloat, KInteropBuffer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeRadialGradientCS(KFloat x, KFloat y, KFloat r, KFloat* colorsArray, KNativePointer colorSpacePtr, KInteropBuffer posArray, KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeRadialGradientCS");
    return nullptr;
}
KOALA_INTEROP_9(Shader_MakeRadialGradientCS, KNativePointer, KFloat, KFloat, KFloat, KFloat*, KNativePointer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeTwoPointConicalGradient(KFloat x0, KFloat y0, KFloat r0, KFloat x1, KFloat y1, KFloat r1, KInteropBuffer colorsArray, KInteropBuffer posArray, KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeTwoPointConicalGradient");
    return nullptr;
}
KOALA_INTEROP_11(Shader_MakeTwoPointConicalGradient, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KInteropBuffer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeTwoPointConicalGradientCS(KFloat x0, KFloat y0, KFloat r0, KFloat x1, KFloat y1, KFloat r1, KFloat* colorsArray, KNativePointer colorSpacePtr, KInteropBuffer posArray, KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeTwoPointConicalGradientCS");
    return nullptr;
}
KOALA_INTEROP_12(Shader_MakeTwoPointConicalGradientCS, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat*, KNativePointer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeSweepGradient(KFloat x, KFloat y, KFloat start, KFloat end, KInteropBuffer colorsArray, KInteropBuffer posArray, KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeSweepGradient");
    return nullptr;
}
KOALA_INTEROP_9(Shader_MakeSweepGradient, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInteropBuffer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeSweepGradientCS(KFloat x, KFloat y, KFloat start, KFloat end, KFloat* colorsArray, KNativePointer colorSpacePtr, KInteropBuffer posArray, KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeSweepGradientCS");
    return nullptr;
}
KOALA_INTEROP_10(Shader_MakeSweepGradientCS, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat*, KNativePointer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeEmpty() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeEmpty");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(Shader_MakeEmpty, KNativePointer)

KNativePointer impl_Shader_MakeColor(KInt color) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeColor");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Shader_MakeColor, KNativePointer, KInt)

KNativePointer impl_Shader_MakeColorCS(KFloat color4f[4], KNativePointer colorSpacePtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeColorCS");
    return nullptr;
}
KOALA_INTEROP_2(Shader_MakeColorCS, KNativePointer, KFloat*, KNativePointer)

KNativePointer impl_Shader_MakeBlend(KInt blendModeInt, KNativePointer dstPtr, KNativePointer srcPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeBlend");
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(Shader_MakeBlend, KNativePointer, KInt, KNativePointer, KNativePointer)

KNativePointer impl_Shader_MakeFractalNoise(KFloat baseFrequencyX, KFloat baseFrequencyY, KInt numOctaves, KFloat seed, KInt tileW, KInt tileH) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeFractalNoise");
    return nullptr;
}
KOALA_INTEROP_DIRECT_6(Shader_MakeFractalNoise, KNativePointer, KFloat, KFloat, KInt, KFloat, KInt, KInt)

KNativePointer impl_Shader_MakeTurbulence(KFloat baseFrequencyX, KFloat baseFrequencyY, KInt numOctaves, KFloat seed, KInt tileW, KInt tileH) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Shader_MakeTurbulence");
    return nullptr;
}
KOALA_INTEROP_DIRECT_6(Shader_MakeTurbulence, KNativePointer, KFloat, KFloat, KInt, KFloat, KInt, KInt)
