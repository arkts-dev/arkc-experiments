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
#include "graphics-interop-utils.h"

static void deleteShaderEffect(OH_Drawing_ShaderEffect* shader) {
    graphics_unregister_ptr(shader);
    OH_Drawing_ShaderEffectDestroy(shader);
}

KNativePointer impl_Shader_GetFinalizer() {
    return fnPtr<OH_Drawing_ShaderEffect>(&deleteShaderEffect);
}
KOALA_INTEROP_DIRECT_0(Shader_GetFinalizer, KNativePointer)

KNativePointer impl_Shader_MakeWithColorFilter(KNativePointer shaderPtr, KNativePointer filterPtr) {
    // Rosen NDK does not provide a way to combine a shader with a color filter directly.
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(Shader_MakeWithColorFilter, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_Shader_MakeLinearGradient(KFloat x0, KFloat y0, KFloat x1, KFloat y1,
                                                        KInteropBuffer colorsArray, KInteropBuffer posArray,
                                                        KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    auto colors = reinterpret_cast<uint32_t*>(colorsArray.data);
    auto pos = reinterpret_cast<float*>(posArray.data);
    KInt count = colorsArray.length / sizeof(uint32_t);
    auto tileMode = static_cast<OH_Drawing_TileMode>(tileModeInt);

    // OH_Drawing_ShaderEffectCreateLinearGradient takes OH_Drawing_Point* (created via OH_Drawing_PointCreate)
    OH_Drawing_Point* beginPt = OH_Drawing_PointCreate(x0, y0);
    OH_Drawing_Point* endPt = OH_Drawing_PointCreate(x1, y1);
    auto* result = OH_Drawing_ShaderEffectCreateLinearGradient(beginPt, endPt, colors, pos, count, tileMode);
    OH_Drawing_PointDestroy(beginPt);
    OH_Drawing_PointDestroy(endPt);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_9(Shader_MakeLinearGradient, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInteropBuffer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeLinearGradientCS(KFloat x0, KFloat y0, KFloat x1, KFloat y1,
                                                          KFloat* colorsArray, KNativePointer colorSpacePtr, KInteropBuffer posArray,
                                                          KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    // Rosen NDK does not support ColorSpace-based gradient creation; return nullptr.
    return nullptr;
}
KOALA_INTEROP_10(Shader_MakeLinearGradientCS, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat*, KNativePointer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeRadialGradient(KFloat x, KFloat y, KFloat r,
                                                        KInteropBuffer colorsArray, KInteropBuffer posArray,
                                                        KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    auto colors = reinterpret_cast<uint32_t*>(colorsArray.data);
    auto pos = reinterpret_cast<float*>(posArray.data);
    KInt count = colorsArray.length / sizeof(uint32_t);
    auto tileMode = static_cast<OH_Drawing_TileMode>(tileModeInt);

    // OH_Drawing_ShaderEffectCreateRadialGradient takes OH_Drawing_Point* (created via OH_Drawing_PointCreate)
    OH_Drawing_Point* centerPt = OH_Drawing_PointCreate(x, y);
    auto* result = OH_Drawing_ShaderEffectCreateRadialGradient(centerPt, r, colors, pos, count, tileMode);
    OH_Drawing_PointDestroy(centerPt);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_8(Shader_MakeRadialGradient, KNativePointer, KFloat, KFloat, KFloat, KInteropBuffer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeRadialGradientCS(KFloat x, KFloat y, KFloat r,
                                                          KFloat* colorsArray, KNativePointer colorSpacePtr,
                                                          KInteropBuffer posArray, KInt tileModeInt,
                                                          KBoolean premultiply, KFloat* matrixArray) {
    // Rosen NDK does not support ColorSpace-based gradient creation; return nullptr.
    return nullptr;
}
KOALA_INTEROP_9(Shader_MakeRadialGradientCS, KNativePointer, KFloat, KFloat, KFloat, KFloat*, KNativePointer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeTwoPointConicalGradient(KFloat x0, KFloat y0, KFloat r0, KFloat x1, KFloat y1, KFloat r1,
                                                                 KInteropBuffer colorsArray, KInteropBuffer posArray, KInt tileModeInt,
                                                                 KBoolean premultiply, KFloat* matrixArray) {
    auto colors = reinterpret_cast<uint32_t*>(colorsArray.data);
    KInt count = colorsArray.length / sizeof(uint32_t);
    auto pos = reinterpret_cast<float*>(posArray.data);
    auto tileMode = static_cast<OH_Drawing_TileMode>(tileModeInt);

    // OH_Drawing_ShaderEffectCreateConicalGradient -> OH_Drawing_ShaderEffectCreateTwoPointConicalGradient
    // Takes OH_Drawing_Point2D* and a matrix parameter
    OH_Drawing_Point2D startPt = rosenPoint(x0, y0);
    OH_Drawing_Point2D endPt = rosenPoint(x1, y1);
    auto* result = OH_Drawing_ShaderEffectCreateTwoPointConicalGradient(&startPt, r0, &endPt, r1, colors, pos, count, tileMode, nullptr);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_11(Shader_MakeTwoPointConicalGradient, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KInteropBuffer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeTwoPointConicalGradientCS(KFloat x0, KFloat y0, KFloat r0, KFloat x1, KFloat y1, KFloat r1,
                                                                   KFloat* colorsArray, KNativePointer colorSpacePtr, KInteropBuffer posArray,
                                                                   KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    // Rosen NDK does not support ColorSpace-based gradient creation; return nullptr.
    return nullptr;
}
KOALA_INTEROP_12(Shader_MakeTwoPointConicalGradientCS, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat*, KNativePointer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeSweepGradient(KFloat x, KFloat y, KFloat start, KFloat end,
                                                       KInteropBuffer colorsArray, KInteropBuffer posArray,
                                                       KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    auto colors = reinterpret_cast<uint32_t*>(colorsArray.data);
    KInt count = colorsArray.length / sizeof(uint32_t);
    auto pos = reinterpret_cast<float*>(posArray.data);
    auto tileMode = static_cast<OH_Drawing_TileMode>(tileModeInt);

    // OH_Drawing_ShaderEffectCreateSweepGradient takes OH_Drawing_Point* (created via OH_Drawing_PointCreate)
    OH_Drawing_Point* centerPt = OH_Drawing_PointCreate(x, y);
    auto* result = OH_Drawing_ShaderEffectCreateSweepGradient(centerPt, colors, pos, count, tileMode);
    OH_Drawing_PointDestroy(centerPt);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_9(Shader_MakeSweepGradient, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInteropBuffer, KInteropBuffer, KInt, KBoolean, KFloat*)


KNativePointer impl_Shader_MakeSweepGradientCS(KFloat x, KFloat y, KFloat start, KFloat end,
                                                         KFloat* colorsArray, KNativePointer colorSpacePtr,
                                                         KInteropBuffer posArray, KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    // Rosen NDK does not support ColorSpace-based gradient creation; return nullptr.
    return nullptr;
}
KOALA_INTEROP_10(Shader_MakeSweepGradientCS, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat*, KNativePointer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeEmpty() {
    // Rosen NDK does not have an empty shader equivalent.
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(Shader_MakeEmpty, KNativePointer)

KNativePointer impl_Shader_MakeColor(KInt color) {
    // OH_Drawing_ShaderEffectCreateColorShader creates a solid color shader.
    auto* result = OH_Drawing_ShaderEffectCreateColorShader(static_cast<uint32_t>(color));
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_1(Shader_MakeColor, KNativePointer, KInt)

KNativePointer impl_Shader_MakeColorCS(KFloat color4f[4], KNativePointer colorSpacePtr) {
    // Rosen NDK does not support ColorSpace-based color shader; return nullptr.
    return nullptr;
}
KOALA_INTEROP_2(Shader_MakeColorCS, KNativePointer, KFloat*, KNativePointer)

KNativePointer impl_Shader_MakeBlend(KInt blendModeInt, KNativePointer dstPtr,  KNativePointer srcPtr) {
    // Rosen NDK does not have a blend shader; return nullptr.
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(Shader_MakeBlend, KNativePointer, KInt, KNativePointer, KNativePointer)

KNativePointer impl_Shader_MakeFractalNoise(KFloat baseFrequencyX, KFloat baseFrequencyY, KInt numOctaves,
                                                      KFloat seed, KInt tileW, KInt tileH) {
    // Rosen NDK does not have fractal noise shader; return nullptr.
    return nullptr;
}
KOALA_INTEROP_DIRECT_6(Shader_MakeFractalNoise, KNativePointer, KFloat, KFloat, KInt, KFloat, KInt, KInt)

KNativePointer impl_Shader_MakeTurbulence(KFloat baseFrequencyX, KFloat baseFrequencyY, KInt numOctaves,
                                                    KFloat seed, KInt tileW, KInt tileH) {
    // Rosen NDK does not have turbulence shader; return nullptr.
    return nullptr;
}
KOALA_INTEROP_DIRECT_6(Shader_MakeTurbulence, KNativePointer, KFloat, KFloat, KInt, KFloat, KInt, KInt)
