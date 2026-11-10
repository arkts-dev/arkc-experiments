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

#include <string_view>
#include "SkColorFilter.h"
#include "SkImageFilter.h"
#include "SkImageFilters.h"
#include "SkPoint3.h"
#include "SkRect.h"
#include "SkRegion.h"

#include "SkSamplingOptions.h"
#include "koala-types.h"
#include "graphics-interop.h"
#include "RefCnt.h"

KNativePointer impl_ImageFilter_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(ImageFilter_GetFinalizer, KNativePointer)

KNativePointer impl_ImageFilter_MakeArithmetic(KFloat k1, KFloat k2, KFloat k3, KFloat k4,
                                                         KBoolean enforcePMColor, KNativePointer bgPtr, KNativePointer fgPtr, KInt cropInts[4]) {
    auto bg = graphics_ptr<SkImageFilter>(bgPtr);
    auto fg = graphics_ptr<SkImageFilter>(fgPtr);
    auto crop = graphics::IRect::make(cropInts);
    auto result = SkImageFilters::Arithmetic(k1, k2, k3, k4, enforcePMColor, sk_ref_sp(bg), sk_ref_sp(fg), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_8(ImageFilter_MakeArithmetic, KNativePointer, KFloat, KFloat, KFloat, KFloat, KBoolean, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeBlend(KInt blendModeInt, KNativePointer bgPtr, KNativePointer fgPtr, KInt cropInts[4]) {
    auto bg = graphics_ptr<SkImageFilter>(bgPtr);
    auto fg = graphics_ptr<SkImageFilter>(fgPtr);
    auto crop = graphics::IRect::make(cropInts);
    auto result = SkImageFilters::Blend(static_cast<SkBlendMode>(blendModeInt), sk_ref_sp(bg), sk_ref_sp(fg), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_4(ImageFilter_MakeBlend, KNativePointer, KInt, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeBlur(KFloat sigmaX, KFloat sigmaY, KInt tileModeInt,
                                                   KNativePointer inputPtr, KInt cropRectInts[4]) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::toSkIRect(cropRectInts);
    auto result = SkImageFilters::Blur(sigmaX, sigmaY, static_cast<SkTileMode>(tileModeInt), sk_ref_sp(input), crop.get()).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_5(ImageFilter_MakeBlur, KNativePointer, KFloat, KFloat, KInt, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeColorFilter(KNativePointer colorFilterPtr, KNativePointer inputPtr, KInt cropRectInts[4]) {
    auto colorFilter = graphics_ptr<SkColorFilter>(colorFilterPtr);
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::ColorFilter(sk_ref_sp(colorFilter), sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_3(ImageFilter_MakeColorFilter, KNativePointer, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeCompose(KNativePointer outerPtr, KNativePointer innerPtr) {
    auto outer = graphics_ptr<SkImageFilter>(outerPtr);
    auto inner = graphics_ptr<SkImageFilter>(innerPtr);
    auto result = SkImageFilters::Compose(sk_ref_sp(outer), sk_ref_sp(inner)).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_DIRECT_2(ImageFilter_MakeCompose, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_ImageFilter_MakeDisplacementMap(KInt xChanInt, KInt yChanInt, KFloat scale,
                                                              KNativePointer displacementPtr, KNativePointer colorPtr,
                                                              KInt* cropRectInts) {
    auto xChan = static_cast<SkColorChannel>(xChanInt);
    auto yChan = static_cast<SkColorChannel>(yChanInt);
    auto displacement = graphics_ptr<SkImageFilter>(displacementPtr);
    auto color = graphics_ptr<SkImageFilter>(colorPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::DisplacementMap(xChan, yChan, scale, sk_ref_sp(displacement), sk_ref_sp(color), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_6(ImageFilter_MakeDisplacementMap, KNativePointer, KInt, KInt, KFloat, KNativePointer, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeDropShadow(KFloat dx, KFloat dy, KFloat sigmaX, KFloat sigmaY,
                                                         KInt color, KNativePointer inputPtr, KInt cropRectInts[4]) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::DropShadow(dx, dy, sigmaX, sigmaY, color, sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_7(ImageFilter_MakeDropShadow, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInt, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeDropShadowOnly(KFloat dx, KFloat dy, KFloat sigmaX, KFloat sigmaY,
                                                             KInt color, KNativePointer inputPtr, KInt cropRectInts[4]) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::DropShadowOnly(dx, dy, sigmaX, sigmaY, color, sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_7(ImageFilter_MakeDropShadowOnly, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInt, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeImage(KNativePointer imagePtr, KFloat srcBuf[4], KFloat dstBuf[4], KFloat samplingModePtr[3]) {
    auto image = graphics_ptr<SkImage>(imagePtr);
    auto src = graphics::skrect::make(srcBuf);
    auto dst = graphics::skrect::make(dstBuf);
    auto result = SkImageFilters::Image(sk_ref_sp(image), src, dst, graphics::SamplingMode::unpackFromFloatArray(samplingModePtr)).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_4(ImageFilter_MakeImage, KNativePointer, KNativePointer, KFloat*, KFloat*, KFloat*)

KNativePointer impl_ImageFilter_MakeMagnifier(KFloat srcBuf[4], KFloat zoomAmount, KFloat inset, KNativePointer inputPtr, KInt cropRectInts[4]) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto src = graphics::skrect::make(srcBuf);
    SkImageFilters::CropRect crop;
    if (cropRectInts) {
        crop = graphics::IRect::make(cropRectInts);
    }
    auto result = SkImageFilters::Magnifier(src, zoomAmount, inset, SkSamplingOptions(), sk_ref_sp(input), crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_5(ImageFilter_MakeMagnifier, KNativePointer, KFloat*, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeMatrixConvolution(KInt kernelW, KInt kernelH, KFloat* kernelArray,
                                                                KFloat gain, KFloat bias, KInt offsetX, KInt offsetY,
                                                                KInt tileModeInt, KBoolean convolveAlpha, KNativePointer inputPtr,
                                                                KInt cropRectInts[4]) {
    SkTileMode tileMode = static_cast<SkTileMode>(tileModeInt);
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::MatrixConvolution(SkISize{kernelW, kernelH}, kernelArray, gain, bias, SkIPoint{offsetX, offsetY}, tileMode, convolveAlpha, sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_11(ImageFilter_MakeMatrixConvolution, KNativePointer, KInt, KInt, KFloat*, KFloat, KFloat, KInt, KInt, KInt, KBoolean, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeMatrixTransform(KFloat matrixArray[9], KFloat samplingModePtr[3], KNativePointer inputPtr) {
    auto matrix = graphicsMatrix(matrixArray);
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto result = SkImageFilters::MatrixTransform(*matrix, graphics::SamplingMode::unpackFromFloatArray(samplingModePtr), sk_ref_sp(input)).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_3(ImageFilter_MakeMatrixTransform, KNativePointer, KFloat*, KFloat*, KNativePointer)

KNativePointer impl_ImageFilter_MakeMerge(KNativePointerArray filtersArray, KInt filtersArraySize, KInt cropRectInts[4]) {
    std::vector<sk_sp<SkImageFilter>> filters(filtersArraySize);
    auto array = reinterpret_cast<SkImageFilter**>(filtersArray);
    for (int i = 0; i < filtersArraySize; ++i) {
        filters[i] = sk_ref_sp(array[i]);
    }
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::Merge(filters.data(), filtersArraySize, &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_3(ImageFilter_MakeMerge, KNativePointer, KNativePointerArray, KInt, KInt*)

KNativePointer impl_ImageFilter_MakeOffset(KFloat dx, KFloat dy, KNativePointer inputPtr, KInt cropRectInts[4]) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::Offset(dx, dy, sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_4(ImageFilter_MakeOffset, KNativePointer, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakePicture(KNativePointer picturePtr, KFloat rectBuf[4]) {
    auto picture =  graphics_ptr<SkPicture>(picturePtr);
    auto result = SkImageFilters::Picture(sk_ref_sp(picture), graphics::skrect::make(rectBuf)).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_2(ImageFilter_MakePicture, KNativePointer, KNativePointer, KFloat*)

KNativePointer impl_ImageFilter_MakeRuntimeShader(KNativePointer runtimeShaderBuilderPtr,
                                                            const KStringPtr& childShaderName, KNativePointer inputPtr) {
    auto input = sk_ref_sp<SkImageFilter>(graphics_ptr<SkImageFilter>(inputPtr));
    auto result = SkImageFilters::RuntimeShader(graphics_ref<SkRuntimeShaderBuilder>(runtimeShaderBuilderPtr), childShaderName.c_str(), input).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_3(ImageFilter_MakeRuntimeShader, KNativePointer, KNativePointer, KStringPtr, KNativePointer)

KNativePointer impl_ImageFilter_MakeRuntimeShaderFromArray(KNativePointer runtimeShaderBuilderPtr,
                                                                     KStringList childShaderNames,
                                                                     KNativePointerArray inputFiltersArray,
                                                                     KInt inputCount) {
    std::vector<std::string_view> names(inputCount);
    std::vector<sk_sp<SkImageFilter>> inputChildren(inputCount);
    auto array = reinterpret_cast<SkImageFilter**>(inputFiltersArray);
    for (int i = 0; i < inputCount; ++i) {
        inputChildren[i] = sk_ref_sp(array[i]);
        names[i] = std::string_view(childShaderNames.strings->at(i).c_str(), childShaderNames.strings->at(i).length());
    }

    auto result = SkImageFilters::RuntimeShader(graphics_ref<SkRuntimeShaderBuilder>(runtimeShaderBuilderPtr), names.data(), inputChildren.data(), inputCount).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_4(ImageFilter_MakeRuntimeShaderFromArray, KNativePointer, KNativePointer, KStringList, KNativePointerArray, KInt)

KNativePointer impl_ImageFilter_MakeTile(KFloat srcBuf[4], KFloat dstBuf[4], KNativePointer inputPtr) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto src = graphics::skrect::make(srcBuf);
    auto dst = graphics::skrect::make(dstBuf);
    auto result = SkImageFilters::Tile(src, dst, sk_ref_sp(input)).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_3(ImageFilter_MakeTile, KNativePointer, KFloat*, KFloat*, KNativePointer)

KNativePointer impl_ImageFilter_MakeDilate(float rx, KFloat ry, KNativePointer inputPtr, KInt cropRectInts[4]) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::Dilate(rx, ry, sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_4(ImageFilter_MakeDilate, KNativePointer, float, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeErode(float rx, KFloat ry, KNativePointer inputPtr, KInt cropRectInts[4]) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::Erode(rx, ry, sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_4(ImageFilter_MakeErode, KNativePointer, float, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeDistantLitDiffuse (KFloat x, KFloat y, KFloat z,
                                                                 KInt lightColor,
                                                                 KFloat surfaceScale,
                                                                 KFloat kd,
                                                                 KNativePointer inputPtr,
                                                                 KInt* cropRectInts) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::DistantLitDiffuse(SkPoint3{x, y, z}, lightColor, surfaceScale, kd, sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_8(ImageFilter_MakeDistantLitDiffuse, KNativePointer, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakePointLitDiffuse(KFloat x, KFloat y, KFloat z,
                                                              KInt lightColor,
                                                              KFloat surfaceScale,
                                                              KFloat kd,
                                                              KNativePointer inputPtr,
                                                              KInt* cropRectInts) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::PointLitDiffuse(SkPoint3{x, y, z}, lightColor, surfaceScale, kd, sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_8(ImageFilter_MakePointLitDiffuse, KNativePointer, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeSpotLitDiffuse(KFloat x0, KFloat y0, KFloat z0,
                                                             KFloat x1, KFloat y1, KFloat z1,
                                                             KFloat falloffExponent, KFloat cutoffAngle, KInt lightColor,
                                                             KFloat surfaceScale, KFloat kd, KNativePointer inputPtr, KInt* cropRectInts) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::SpotLitDiffuse(SkPoint3{x0, y0, z0}, SkPoint3{x1, y1, z1},
                                                 falloffExponent, cutoffAngle, lightColor, surfaceScale, kd, sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_13(ImageFilter_MakeSpotLitDiffuse, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakeDistantLitSpecular(KFloat x, KFloat y, KFloat z,
                                                                 KInt lightColor,
                                                                 KFloat surfaceScale,
                                                                 KFloat ks,
                                                                 KFloat shininess,
                                                                 KNativePointer inputPtr,
                                                                 KInt* cropRectInts) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::DistantLitSpecular(SkPoint3{x, y, z}, lightColor, surfaceScale, ks, shininess, sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_9(ImageFilter_MakeDistantLitSpecular, KNativePointer, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KFloat, KNativePointer, KInt*)

KNativePointer impl_ImageFilter_MakePointLitSpecular(KFloat x, KFloat y, KFloat z,
                                                               KInt lightColor,
                                                               KFloat surfaceScale,
                                                               KFloat ks,
                                                               KFloat shininess,
                                                               KNativePointer inputPtr,
                                                               KInt* cropRectInts) {
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::PointLitSpecular(SkPoint3{x, y, z}, lightColor, surfaceScale, ks, shininess, sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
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
    auto input = graphics_ptr<SkImageFilter>(inputPtr);
    auto crop = graphics::IRect::make(cropRectInts);
    auto result = SkImageFilters::SpotLitSpecular(SkPoint3{x0, y0, z0}, SkPoint3{x1, y1, z1},
                                                  falloffExponent, cutoffAngle, lightColor, surfaceScale, ks, shininess, sk_ref_sp(input), &crop).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_14(ImageFilter_MakeSpotLitSpecular, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KInt, KFloat, KFloat, KFloat, KNativePointer, KInt*)
