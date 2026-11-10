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

static void deleteImageFilter(OH_Drawing_ImageFilter* filter) {
    graphics_unregister_ptr(filter);
    OH_Drawing_ImageFilterDestroy(filter);
}

KNativePointer impl_ImageFilter_GetFinalizer() {
    return fnPtr<OH_Drawing_ImageFilter>(&deleteImageFilter);
}
KOALA_INTEROP_DIRECT_0(ImageFilter_GetFinalizer, KNativePointer)

KNativePointer impl_ImageFilter_MakeArithmetic(KFloat k1, KFloat k2, KFloat k3, KFloat k4,
                                                         KBoolean enforcePMColor, KNativePointer bgPtr, KNativePointer fgPtr, KInt cropInts[4]) {
    // Rosen NDK does not have OH_Drawing_ImageFilterCreateArithmetic; return nullptr.
    // auto* bg = graphics_ptr<OH_Drawing_ImageFilter>(bgPtr);
    // auto* fg = graphics_ptr<OH_Drawing_ImageFilter>(fgPtr);
    // auto* result = OH_Drawing_ImageFilterCreateArithmetic(k1, k2, k3, k4, enforcePMColor, bg, fg);
    return nullptr;
}
KOALA_INTEROP_8(ImageFilter_MakeArithmetic, KNativePointer, KFloat, KFloat, KFloat, KFloat, KBoolean, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeBlend(KInt blendModeInt, KNativePointer bgPtr, KNativePointer fgPtr, KInt cropInts[4]) {
    // Rosen NDK does not have blend image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_4(ImageFilter_MakeBlend, KNativePointer, KInt, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeBlur(KFloat sigmaX, KFloat sigmaY, KInt tileModeInt,
                                                   KNativePointer inputPtr, KInt cropRectInts[4]) {
    auto* input = graphics_ptr<OH_Drawing_ImageFilter>(inputPtr);
    auto tileMode = static_cast<OH_Drawing_TileMode>(tileModeInt);
    auto* result = OH_Drawing_ImageFilterCreateBlur(sigmaX, sigmaY, tileMode, input);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_5(ImageFilter_MakeBlur, KNativePointer, KFloat, KFloat, KInt, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeColorFilter(KNativePointer colorFilterPtr, KNativePointer inputPtr, KInt cropRectInts[4]) {
    auto* colorFilter = graphics_ptr<OH_Drawing_ColorFilter>(colorFilterPtr);
    auto* input = graphics_ptr<OH_Drawing_ImageFilter>(inputPtr);
    // OH_Drawing_ImageFilterCreateColorFilter -> OH_Drawing_ImageFilterCreateFromColorFilter
    auto* result = OH_Drawing_ImageFilterCreateFromColorFilter(colorFilter, input);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_3(ImageFilter_MakeColorFilter, KNativePointer, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeCompose(KNativePointer outerPtr, KNativePointer innerPtr) {
    // Rosen NDK does not have OH_Drawing_ImageFilterCreateCompose; return nullptr.
    // auto* outer = graphics_ptr<OH_Drawing_ImageFilter>(outerPtr);
    // auto* inner = graphics_ptr<OH_Drawing_ImageFilter>(innerPtr);
    // auto* result = OH_Drawing_ImageFilterCreateCompose(outer, inner);
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(ImageFilter_MakeCompose, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_ImageFilter_MakeDisplacementMap(KInt xChanInt, KInt yChanInt, KFloat scale,
                                                              KNativePointer displacementPtr, KNativePointer colorPtr,
                                                              KInt* cropRectInts) {
    // Rosen NDK does not have displacement map image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_6(ImageFilter_MakeDisplacementMap, KNativePointer, KInt, KInt, KFloat, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeDropShadow(KFloat dx, KFloat dy, KFloat sigmaX, KFloat sigmaY,
                                                         KInt color, KNativePointer inputPtr, KInt cropRectInts[4]) {
    // Rosen NDK does not have OH_Drawing_ImageFilterCreateDropShadow; return nullptr.
    // auto* input = graphics_ptr<OH_Drawing_ImageFilter>(inputPtr);
    // auto* result = OH_Drawing_ImageFilterCreateDropShadow(dx, dy, sigmaX, sigmaY, static_cast<uint32_t>(color), input);
    return nullptr;
}
KOALA_INTEROP_7(ImageFilter_MakeDropShadow, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInt, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeDropShadowOnly(KFloat dx, KFloat dy, KFloat sigmaX, KFloat sigmaY,
                                                             KInt color, KNativePointer inputPtr, KInt cropRectInts[4]) {
    // Rosen NDK does not have drop-shadow-only image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_7(ImageFilter_MakeDropShadowOnly, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInt, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeImage(KNativePointer imagePtr, KFloat srcBuf[4], KFloat dstBuf[4], KFloat samplingModePtr[3]) {
    // Rosen NDK does not have image image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_4(ImageFilter_MakeImage, KNativePointer, KNativePointer, KFloat*, KFloat*, KFloat*)

KNativePointer impl_ImageFilter_MakeMagnifier(KFloat srcBuf[4], KFloat zoomAmount, KFloat inset, KNativePointer inputPtr, KInt cropRectInts[4]) {
    // Rosen NDK does not have magnifier image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_5(ImageFilter_MakeMagnifier, KNativePointer, KFloat*, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeMatrixConvolution(KInt kernelW, KInt kernelH, KFloat* kernelArray,
                                                                KFloat gain, KFloat bias, KInt offsetX, KInt offsetY,
                                                                KInt tileModeInt, KBoolean convolveAlpha, KNativePointer inputPtr,
                                                                KInt cropRectInts[4]) {
    // Rosen NDK does not have matrix convolution image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_11(ImageFilter_MakeMatrixConvolution, KNativePointer, KInt, KInt, KFloat*, KFloat, KFloat, KInt, KInt, KInt, KBoolean, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeMatrixTransform(KFloat matrixArray[9], KFloat samplingModePtr[3], KNativePointer inputPtr) {
    // Rosen NDK does not have OH_Drawing_ImageFilterCreateMatrix; return nullptr.
    // auto* input = graphics_ptr<OH_Drawing_ImageFilter>(inputPtr);
    // auto* matrix = OH_Drawing_MatrixCreate();
    // OH_Drawing_MatrixSetMatrix(matrix,
    //     matrixArray[0], matrixArray[1], matrixArray[2],
    //     matrixArray[3], matrixArray[4], matrixArray[5],
    //     matrixArray[6], matrixArray[7], matrixArray[8]);
    // auto* result = OH_Drawing_ImageFilterCreateMatrix(matrix, input);
    // OH_Drawing_MatrixDestroy(matrix);
    return nullptr;
}
KOALA_INTEROP_3(ImageFilter_MakeMatrixTransform, KNativePointer, KFloat*, KFloat*, KNativePointer)

KNativePointer impl_ImageFilter_MakeMerge(KNativePointerArray filtersArray, KInt filtersArraySize, KInt cropRectInts[4]) {
    // Rosen NDK does not have merge image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_3(ImageFilter_MakeMerge, KNativePointer, KNativePointerArray, KInt, KInt*)

KNativePointer impl_ImageFilter_MakeOffset(KFloat dx, KFloat dy, KNativePointer inputPtr, KInt cropRectInts[4]) {
    // Rosen NDK does not have OH_Drawing_ImageFilterCreateOffset; return nullptr.
    // auto* input = graphics_ptr<OH_Drawing_ImageFilter>(inputPtr);
    // auto* result = OH_Drawing_ImageFilterCreateOffset(dx, dy, input);
    return nullptr;
}
KOALA_INTEROP_4(ImageFilter_MakeOffset, KNativePointer, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakePicture(KNativePointer picturePtr, KFloat rectBuf[4]) {
    // Rosen NDK does not have picture image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_2(ImageFilter_MakePicture, KNativePointer, KNativePointer, KFloat*)

KNativePointer impl_ImageFilter_MakeRuntimeShader(KNativePointer runtimeShaderBuilderPtr,
                                                            const KStringPtr& childShaderName, KNativePointer inputPtr) {
    // Rosen NDK does not have runtime shader image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_3(ImageFilter_MakeRuntimeShader, KNativePointer, KNativePointer, KStringPtr, KNativePointer)

KNativePointer impl_ImageFilter_MakeRuntimeShaderFromArray(KNativePointer runtimeShaderBuilderPtr,
                                                                     KStringList childShaderNames,
                                                                     KNativePointerArray inputFiltersArray,
                                                                     KInt inputCount) {
    // Rosen NDK does not have runtime shader image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_4(ImageFilter_MakeRuntimeShaderFromArray, KNativePointer, KNativePointer, KStringList, KNativePointerArray, KInt)

KNativePointer impl_ImageFilter_MakeTile(KFloat srcBuf[4], KFloat dstBuf[4], KNativePointer inputPtr) {
    // Rosen NDK does not have tile image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_3(ImageFilter_MakeTile, KNativePointer, KFloat*, KFloat*, KNativePointer)

KNativePointer impl_ImageFilter_MakeDilate(float rx, KFloat ry, KNativePointer inputPtr, KInt cropRectInts[4]) {
    // Rosen NDK does not have dilate image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_4(ImageFilter_MakeDilate, KNativePointer, float, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeErode(float rx, KFloat ry, KNativePointer inputPtr, KInt cropRectInts[4]) {
    // Rosen NDK does not have erode image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_4(ImageFilter_MakeErode, KNativePointer, float, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeDistantLitDiffuse (KFloat x, KFloat y, KFloat z,
                                                                 KInt lightColor,
                                                                 KFloat surfaceScale,
                                                                 KFloat kd,
                                                                 KNativePointer inputPtr,
                                                                 KInt* cropRectInts) {
    // Rosen NDK does not have distant lit diffuse image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_8(ImageFilter_MakeDistantLitDiffuse, KNativePointer, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakePointLitDiffuse(KFloat x, KFloat y, KFloat z,
                                                              KInt lightColor,
                                                              KFloat surfaceScale,
                                                              KFloat kd,
                                                              KNativePointer inputPtr,
                                                              KInt* cropRectInts) {
    // Rosen NDK does not have point lit diffuse image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_8(ImageFilter_MakePointLitDiffuse, KNativePointer, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeSpotLitDiffuse(KFloat x0, KFloat y0, KFloat z0,
                                                             KFloat x1, KFloat y1, KFloat z1,
                                                             KFloat falloffExponent, KFloat cutoffAngle, KInt lightColor,
                                                             KFloat surfaceScale, KFloat kd, KNativePointer inputPtr, KInt* cropRectInts) {
    // Rosen NDK does not have spot lit diffuse image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_13(ImageFilter_MakeSpotLitDiffuse, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeDistantLitSpecular(KFloat x, KFloat y, KFloat z,
                                                                 KInt lightColor,
                                                                 KFloat surfaceScale,
                                                                 KFloat ks,
                                                                 KFloat shininess,
                                                                 KNativePointer inputPtr,
                                                                 KInt* cropRectInts) {
    // Rosen NDK does not have distant lit specular image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_9(ImageFilter_MakeDistantLitSpecular, KNativePointer, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakePointLitSpecular(KFloat x, KFloat y, KFloat z,
                                                               KInt lightColor,
                                                               KFloat surfaceScale,
                                                               KFloat ks,
                                                               KFloat shininess,
                                                               KNativePointer inputPtr,
                                                               KInt* cropRectInts) {
    // Rosen NDK does not have point lit specular image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_9(ImageFilter_MakePointLitSpecular, KNativePointer, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeSpotLitSpecular(KFloat x0, KFloat y0, KFloat z0,
                                                              KFloat x1, KFloat y1, KFloat z1,
                                                              KFloat falloffExponent,
                                                              KFloat cutoffAngle,
                                                              KInt lightColor,
                                                              KFloat surfaceScale,
                                                              KFloat ks,
                                                              KFloat shininess,
                                                              KNativePointer inputPtr,
                                                              KInt* cropRectInts) {
    // Rosen NDK does not have spot lit specular image filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_14(ImageFilter_MakeSpotLitSpecular, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KFloat, KNativePointer, KInt*)
