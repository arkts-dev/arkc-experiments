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

#include <bit>
#include <iostream>
#include <vector>
#include "SkColorFilter.h"
#include "SkShader.h"
#include "include/effects/SkGradient.h"
#include "SkPerlinNoiseShader.h"
#include "SkSize.h"
#include "graphics-interop.h"
#include "graphics-interop-utils.h"
#include "RefCnt.h"

KNativePointer impl_Shader_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(Shader_GetFinalizer, KNativePointer)

KNativePointer impl_Shader_MakeWithColorFilter(KNativePointer shaderPtr, KNativePointer filterPtr) {
    auto filter = graphics_ptr<SkColorFilter>(filterPtr);
    return graphics_register_refptr(graphics_ptr<SkShader>(shaderPtr)->makeWithColorFilter(sk_ref_sp(filter)).release());
}
KOALA_INTEROP_DIRECT_2(Shader_MakeWithColorFilter, KNativePointer, KNativePointer, KNativePointer)

// Helper: convert SkColor array from interop buffer to SkColor4f vector.
// SkGradient/SkShaders API in m152 uses SkColor4f, not SkColor.
static std::vector<SkColor4f> skColorsToColor4f(KInteropBuffer colorsArray) {
    KInt count = static_cast<KInt>(colorsArray.length / sizeof(SkColor));
    std::vector<SkColor4f> result(static_cast<size_t>(count));
    auto colorSkPtr = ptr<SkColor>(colorsArray.data);
    for (KInt i = 0; i < count; i++) {
        result[static_cast<size_t>(i)] = SkColor4f::FromColor(colorSkPtr[i]);
    }
    return result;
}

KNativePointer impl_Shader_MakeLinearGradient(KFloat x0, KFloat y0, KFloat x1, KFloat y1,
                                                        KInteropBuffer colorsArray, KInteropBuffer posArray,
                                                        KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    SkPoint pts[2] {SkPoint::Make(x0, y0), SkPoint::Make(x1, y1)};
    KInt count = static_cast<KInt>(colorsArray.length / sizeof(SkColor));
    // Convert SkColor to SkColor4f
    std::vector<SkColor4f> color4fVec(static_cast<size_t>(count));
    auto colorSkPtr = ptr<SkColor>(colorsArray.data);
    for (KInt i = 0; i < count; i++) {
        color4fVec[static_cast<size_t>(i)] = SkColor4f::FromColor(colorSkPtr[i]);
    }
    auto pos = ptr<float>(posArray.data);
    KInt posCount = static_cast<KInt>(posArray.length / sizeof(float));
    auto tileMode = static_cast<SkTileMode>(tileModeInt);
    auto localMatrix = graphicsMatrix(matrixArray);
    SkGradient::Interpolation interp{premultiply ? SkGradient::Interpolation::InPremul::kYes : SkGradient::Interpolation::InPremul::kNo};
    SkGradient::Colors gcolors(SkSpan<const SkColor4f>(color4fVec.data(), static_cast<size_t>(count)),
                               SkSpan<const float>(pos, static_cast<size_t>(posCount)),
                               tileMode);
    SkGradient grad(gcolors, interp);
    auto result = SkShaders::LinearGradient(pts, grad, localMatrix.get()).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_9(Shader_MakeLinearGradient, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInteropBuffer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeLinearGradientCS(KFloat x0, KFloat y0, KFloat x1, KFloat y1,
                                                          KFloat* colorsArray, KNativePointer colorSpacePtr, KInteropBuffer posArray,
                                                          KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    SkPoint pts[2] {SkPoint::Make(x0, y0), SkPoint::Make(x1, y1)};
    KInt count = static_cast<KInt>(colorsArray[0]);
    auto color4fPtr = ptr<SkColor4f>(colorsArray + 1);
    auto colorSpace = sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr));
    auto pos = ptr<float>(posArray.data);
    KInt posCount = static_cast<KInt>(posArray.length / sizeof(float));
    auto tileMode = static_cast<SkTileMode>(tileModeInt);
    auto localMatrix = graphicsMatrix(matrixArray);
    SkGradient::Interpolation interp{premultiply ? SkGradient::Interpolation::InPremul::kYes : SkGradient::Interpolation::InPremul::kNo};
    SkGradient::Colors gcolors(SkSpan<const SkColor4f>(color4fPtr, static_cast<size_t>(count)),
                               SkSpan<const float>(pos, static_cast<size_t>(posCount)),
                               tileMode, colorSpace);
    SkGradient grad(gcolors, interp);
    auto result = SkShaders::LinearGradient(pts, grad, localMatrix.get()).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_10(Shader_MakeLinearGradientCS, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat*, KNativePointer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeRadialGradient(KFloat x, KFloat y, KFloat r,
                                                        KInteropBuffer colorsArray, KInteropBuffer posArray,
                                                        KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    KInt count = static_cast<KInt>(colorsArray.length / sizeof(SkColor));
    std::vector<SkColor4f> color4fVec(static_cast<size_t>(count));
    auto colorSkPtr = ptr<SkColor>(colorsArray.data);
    for (KInt i = 0; i < count; i++) {
        color4fVec[static_cast<size_t>(i)] = SkColor4f::FromColor(colorSkPtr[i]);
    }
    auto pos = ptr<float>(posArray.data);
    KInt posCount = static_cast<KInt>(posArray.length / sizeof(float));
    auto tileMode = static_cast<SkTileMode>(tileModeInt);
    auto localMatrix = graphicsMatrix(matrixArray);
    SkGradient::Interpolation interp{premultiply ? SkGradient::Interpolation::InPremul::kYes : SkGradient::Interpolation::InPremul::kNo};
    SkGradient::Colors gcolors(SkSpan<const SkColor4f>(color4fVec.data(), static_cast<size_t>(count)),
                               SkSpan<const float>(pos, static_cast<size_t>(posCount)),
                               tileMode);
    SkGradient grad(gcolors, interp);
    auto result = SkShaders::RadialGradient(SkPoint::Make(x, y), r, grad, localMatrix.get()).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_8(Shader_MakeRadialGradient, KNativePointer, KFloat, KFloat, KFloat, KInteropBuffer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeRadialGradientCS(KFloat x, KFloat y, KFloat r,
                                                          KFloat* colorsArray, KNativePointer colorSpacePtr,
                                                          KInteropBuffer posArray, KInt tileModeInt,
                                                          KBoolean premultiply, KFloat* matrixArray) {
    KInt count = static_cast<KInt>(colorsArray[0]);
    auto color4fPtr = ptr<SkColor4f>(colorsArray + 1);
    auto colorSpace = sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr));
    auto pos = ptr<float>(posArray.data);
    KInt posCount = static_cast<KInt>(posArray.length / sizeof(float));
    auto tileMode = static_cast<SkTileMode>(tileModeInt);
    auto localMatrix = graphicsMatrix(matrixArray);
    SkGradient::Interpolation interp{premultiply ? SkGradient::Interpolation::InPremul::kYes : SkGradient::Interpolation::InPremul::kNo};
    SkGradient::Colors gcolors(SkSpan<const SkColor4f>(color4fPtr, static_cast<size_t>(count)),
                               SkSpan<const float>(pos, static_cast<size_t>(posCount)),
                               tileMode, colorSpace);
    SkGradient grad(gcolors, interp);
    auto result = SkShaders::RadialGradient(SkPoint::Make(x, y), r, grad, localMatrix.get()).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_9(Shader_MakeRadialGradientCS, KNativePointer, KFloat, KFloat, KFloat, KFloat*, KNativePointer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeTwoPointConicalGradient(KFloat x0, KFloat y0, KFloat r0, KFloat x1, KFloat y1, KFloat r1,
                                                                 KInteropBuffer colorsArray, KInteropBuffer posArray, KInt tileModeInt,
                                                                 KBoolean premultiply, KFloat* matrixArray) {
    KInt count = static_cast<KInt>(colorsArray.length / sizeof(SkColor));
    std::vector<SkColor4f> color4fVec(static_cast<size_t>(count));
    auto colorSkPtr = ptr<SkColor>(colorsArray.data);
    for (KInt i = 0; i < count; i++) {
        color4fVec[static_cast<size_t>(i)] = SkColor4f::FromColor(colorSkPtr[i]);
    }
    auto pos = ptr<float>(posArray.data);
    KInt posCount = static_cast<KInt>(posArray.length / sizeof(float));
    auto tileMode = static_cast<SkTileMode>(tileModeInt);
    auto localMatrix = graphicsMatrix(matrixArray);
    SkGradient::Interpolation interp{premultiply ? SkGradient::Interpolation::InPremul::kYes : SkGradient::Interpolation::InPremul::kNo};
    SkGradient::Colors gcolors(SkSpan<const SkColor4f>(color4fVec.data(), static_cast<size_t>(count)),
                               SkSpan<const float>(pos, static_cast<size_t>(posCount)),
                               tileMode);
    SkGradient grad(gcolors, interp);
    auto result = SkShaders::TwoPointConicalGradient(SkPoint::Make(x0, y0), r0, SkPoint::Make(x1, y1), r1, grad, localMatrix.get()).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_11(Shader_MakeTwoPointConicalGradient, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KInteropBuffer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeTwoPointConicalGradientCS(KFloat x0, KFloat y0, KFloat r0, KFloat x1, KFloat y1, KFloat r1,
                                                                   KFloat* colorsArray, KNativePointer colorSpacePtr, KInteropBuffer posArray,
                                                                   KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    KInt count = static_cast<KInt>(colorsArray[0]);
    auto color4fPtr = ptr<SkColor4f>(colorsArray + 1);
    auto colorSpace = sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr));
    auto pos = ptr<float>(posArray.data);
    KInt posCount = static_cast<KInt>(posArray.length / sizeof(float));
    auto tileMode = static_cast<SkTileMode>(tileModeInt);
    auto localMatrix = graphicsMatrix(matrixArray);
    SkGradient::Interpolation interp{premultiply ? SkGradient::Interpolation::InPremul::kYes : SkGradient::Interpolation::InPremul::kNo};
    SkGradient::Colors gcolors(SkSpan<const SkColor4f>(color4fPtr, static_cast<size_t>(count)),
                               SkSpan<const float>(pos, static_cast<size_t>(posCount)),
                               tileMode, colorSpace);
    SkGradient grad(gcolors, interp);
    auto result = SkShaders::TwoPointConicalGradient(SkPoint::Make(x0, y0), r0, SkPoint::Make(x1, y1), r1, grad, localMatrix.get()).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_12(Shader_MakeTwoPointConicalGradientCS, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat, KFloat*, KNativePointer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeSweepGradient(KFloat x, KFloat y, KFloat start, KFloat end,
                                                       KInteropBuffer colorsArray, KInteropBuffer posArray,
                                                       KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    KInt count = static_cast<KInt>(colorsArray.length / sizeof(SkColor));
    std::vector<SkColor4f> color4fVec(static_cast<size_t>(count));
    auto colorSkPtr = ptr<SkColor>(colorsArray.data);
    for (KInt i = 0; i < count; i++) {
        color4fVec[static_cast<size_t>(i)] = SkColor4f::FromColor(colorSkPtr[i]);
    }
    auto pos = ptr<float>(posArray.data);
    KInt posCount = static_cast<KInt>(posArray.length / sizeof(float));
    auto tileMode = static_cast<SkTileMode>(tileModeInt);
    auto localMatrix = graphicsMatrix(matrixArray);
    SkGradient::Interpolation interp{premultiply ? SkGradient::Interpolation::InPremul::kYes : SkGradient::Interpolation::InPremul::kNo};
    SkGradient::Colors gcolors(SkSpan<const SkColor4f>(color4fVec.data(), static_cast<size_t>(count)),
                               SkSpan<const float>(pos, static_cast<size_t>(posCount)),
                               tileMode);
    SkGradient grad(gcolors, interp);
    auto result = SkShaders::SweepGradient(SkPoint::Make(x, y), start, end, grad, localMatrix.get()).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_9(Shader_MakeSweepGradient, KNativePointer, KFloat, KFloat, KFloat, KFloat, KInteropBuffer, KInteropBuffer, KInt, KBoolean, KFloat*)


KNativePointer impl_Shader_MakeSweepGradientCS(KFloat x, KFloat y, KFloat start, KFloat end,
                                                         KFloat* colorsArray, KNativePointer colorSpacePtr,
                                                         KInteropBuffer posArray, KInt tileModeInt, KBoolean premultiply, KFloat* matrixArray) {
    KInt count = static_cast<KInt>(colorsArray[0]);
    auto color4fPtr = ptr<SkColor4f>(colorsArray + 1);
    auto colorSpace = sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr));
    auto pos = ptr<float>(posArray.data);
    KInt posCount = static_cast<KInt>(posArray.length / sizeof(float));
    auto tileMode = static_cast<SkTileMode>(tileModeInt);
    auto localMatrix = graphicsMatrix(matrixArray);
    SkGradient::Interpolation interp{premultiply ? SkGradient::Interpolation::InPremul::kYes : SkGradient::Interpolation::InPremul::kNo};
    SkGradient::Colors gcolors(SkSpan<const SkColor4f>(color4fPtr, static_cast<size_t>(count)),
                               SkSpan<const float>(pos, static_cast<size_t>(posCount)),
                               tileMode, colorSpace);
    SkGradient grad(gcolors, interp);
    auto result = SkShaders::SweepGradient(SkPoint::Make(x, y), start, end, grad, localMatrix.get()).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_10(Shader_MakeSweepGradientCS, KNativePointer, KFloat, KFloat, KFloat, KFloat, KFloat*, KNativePointer, KInteropBuffer, KInt, KBoolean, KFloat*)

KNativePointer impl_Shader_MakeEmpty() {
    return graphics_register_refptr(SkShaders::Empty().release());
}
KOALA_INTEROP_DIRECT_0(Shader_MakeEmpty, KNativePointer)

KNativePointer impl_Shader_MakeColor(KInt color) {
    return graphics_register_refptr(SkShaders::Color(color).release());
}
KOALA_INTEROP_DIRECT_1(Shader_MakeColor, KNativePointer, KInt)

KNativePointer impl_Shader_MakeColorCS(KFloat color4f[4], KNativePointer colorSpacePtr) {
    auto result = SkShaders::Color(SkColor4f{color4f[0], color4f[1], color4f[2], color4f[3]}, sk_ref_sp<SkColorSpace>(graphics_ptr<SkColorSpace>(colorSpacePtr))).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_2(Shader_MakeColorCS, KNativePointer, KFloat*, KNativePointer)

KNativePointer impl_Shader_MakeBlend(KInt blendModeInt, KNativePointer dstPtr,  KNativePointer srcPtr) {
    auto dst = graphics_ptr<SkShader>(dstPtr);
    auto src = graphics_ptr<SkShader>(srcPtr);
    auto blendMode = static_cast<SkBlendMode>(blendModeInt);
    auto result = SkShaders::Blend(blendMode, sk_ref_sp<SkShader>(dst), sk_ref_sp<SkShader>(src)).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_DIRECT_3(Shader_MakeBlend, KNativePointer, KInt, KNativePointer, KNativePointer)

KNativePointer impl_Shader_MakeFractalNoise(KFloat baseFrequencyX, KFloat baseFrequencyY, KInt numOctaves,
                                                      KFloat seed, KInt tileW, KInt tileH) {
    auto tileSize = SkISize::Make(tileW, tileH);
    auto result = SkShaders::MakeFractalNoise(baseFrequencyX, baseFrequencyY, numOctaves, seed, &tileSize).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_DIRECT_6(Shader_MakeFractalNoise, KNativePointer, KFloat, KFloat, KInt, KFloat, KInt, KInt)

KNativePointer impl_Shader_MakeTurbulence(KFloat baseFrequencyX, KFloat baseFrequencyY, KInt numOctaves,
                                                    KFloat seed, KInt tileW, KInt tileH) {
    auto tileSize = SkISize::Make(tileW, tileH);
    auto result = SkShaders::MakeTurbulence(baseFrequencyX, baseFrequencyY, numOctaves, seed, &tileSize).release();
    return graphics_register_refptr(result);
}
KOALA_INTEROP_DIRECT_6(Shader_MakeTurbulence, KNativePointer, KFloat, KFloat, KInt, KFloat, KInt, KInt)
