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

#include <iostream>
#include "SkColorFilter.h"
#include "SkColorMatrixFilter.h"
#include "SkHighContrastFilter.h"
#include "SkLumaColorFilter.h"
#include "SkOverdrawColorFilter.h"

#include "common-interop.h"
#include "RefCnt.h"
#include "graphics-interop.h"

KNativePointer impl_ColorFilter_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(ColorFilter_GetFinalizer, KNativePointer)

KInt impl_ColorFilter_FilterColor(KNativePointer filterPtr, KInt color) {
    SkColor skColor = static_cast<SkColor>(color);
    return static_cast<KInt>(graphics_ptr<SkColorFilter>(filterPtr)->filterColor4f(SkColor4f::FromColor(skColor), nullptr, nullptr).toSkColor());
}
KOALA_INTEROP_DIRECT_2(ColorFilter_FilterColor, KInt, KNativePointer, KInt)

KBoolean impl_ColorFilter_IsAlphaUnchanged(KNativePointer filterPtr) {
    return graphics_ptr<SkColorFilter>(filterPtr)->isAlphaUnchanged();
}
KOALA_INTEROP_DIRECT_1(ColorFilter_IsAlphaUnchanged, KBoolean, KNativePointer)

KBoolean impl_ColorFilter_AsAColorMatrix(KNativePointer filterPtr, KInteropBuffer matrix) {
    return graphics_ptr<SkColorFilter>(filterPtr)->asAColorMatrix(reinterpret_cast<KFloat*>(matrix.data));
}
KOALA_INTEROP_2(ColorFilter_AsAColorMatrix, KBoolean, KNativePointer, KInteropBuffer)

KBoolean impl_ColorFilter_AsAColorMode(KNativePointer filterPtr, KInteropBuffer values) {
    auto* ints = reinterpret_cast<KInt*>(values.data);
    auto color = static_cast<SkColor>(ints[0]);
    auto mode = static_cast<SkBlendMode>(ints[1]);

    bool success = graphics_ptr<SkColorFilter>(filterPtr)->asAColorMode(&color, &mode);
    ints[0] = static_cast<KInt>(color);
    ints[1] = static_cast<KInt>(mode);
    return success;
}
KOALA_INTEROP_2(ColorFilter_AsAColorMode, KBoolean, KNativePointer, KInteropBuffer)

KNativePointer impl_ColorFilter_MakeComposed(KNativePointer outerPtr, KNativePointer innerPtr) {
    auto* outer = graphics_ptr<SkColorFilter>(outerPtr);
    auto* inner = graphics_ptr<SkColorFilter>(innerPtr);
    return graphics_register_refptr(SkColorFilters::Compose(sk_ref_sp(outer), sk_ref_sp(inner)).release());
}
KOALA_INTEROP_DIRECT_2(ColorFilter_MakeComposed, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_ColorFilter_MakeBlend(KInt colorInt, KInt modeInt) {
    auto color = static_cast<SkColor>(colorInt);
    auto mode = static_cast<SkBlendMode>(modeInt);
    return graphics_register_refptr(SkColorFilters::Blend(color, mode).release());
}
KOALA_INTEROP_DIRECT_2(ColorFilter_MakeBlend, KNativePointer, KInt, KInt)

KNativePointer impl_ColorFilter_MakeMatrix(KInteropBuffer rowMajorData) {
    return graphics_register_refptr(SkColorFilters::Matrix(reinterpret_cast<KFloat*>(rowMajorData.data)).release());
}
KOALA_INTEROP_1(ColorFilter_MakeMatrix, KNativePointer, KInteropBuffer)

KNativePointer impl_ColorFilter_MakeHSLAMatrix(KFloat rowMajor[20]) {
    return graphics_register_refptr(SkColorFilters::HSLAMatrix(rowMajor).release());
}
KOALA_INTEROP_1(ColorFilter_MakeHSLAMatrix, KNativePointer, KFloat*)

KNativePointer impl_ColorFilter_GetLinearToSRGBGamma() {
    return graphics_register_refptr(SkColorFilters::LinearToSRGBGamma().release());
}
KOALA_INTEROP_DIRECT_0(ColorFilter_GetLinearToSRGBGamma, KNativePointer)

KNativePointer impl_ColorFilter_GetSRGBToLinearGamma() {
    return graphics_register_refptr(SkColorFilters::SRGBToLinearGamma().release());
}
KOALA_INTEROP_DIRECT_0(ColorFilter_GetSRGBToLinearGamma, KNativePointer)

KNativePointer impl_ColorFilter_MakeLerp(KFloat t, KNativePointer dstPtr, KNativePointer srcPtr) {
    auto* dst = graphics_ptr<SkColorFilter>(dstPtr);
    auto* src = graphics_ptr<SkColorFilter>(srcPtr);
    return graphics_register_refptr(SkColorFilters::Lerp(t, sk_ref_sp(dst), sk_ref_sp(src)).release());
}
KOALA_INTEROP_DIRECT_3(ColorFilter_MakeLerp, KNativePointer, KFloat, KNativePointer, KNativePointer)

KNativePointer impl_ColorFilter_MakeLighting(KInt mul, KInt add) {
    return graphics_register_refptr(SkColorMatrixFilter::MakeLightingFilter(mul, add).release());
}
KOALA_INTEROP_DIRECT_2(ColorFilter_MakeLighting, KNativePointer, KInt, KInt)

KNativePointer impl_ColorFilter_MakeHighContrast(KBoolean grayscale, KInt inversionModeInt, KFloat contrast) {
    SkHighContrastConfig config(grayscale, static_cast<SkHighContrastConfig::InvertStyle>(inversionModeInt), contrast);
    return graphics_register_refptr(SkHighContrastFilter::Make(config).release());
}
KOALA_INTEROP_DIRECT_3(ColorFilter_MakeHighContrast, KNativePointer, KBoolean, KInt, KFloat)

KNativePointer impl_ColorFilter_MakeTable(KInteropBuffer table) {
    if (table.data == nullptr || table.length < 256) {
        return nullptr;
    }
    return graphics_register_refptr(SkColorFilters::Table(reinterpret_cast<const uint8_t*>(table.data)).release());
}
KOALA_INTEROP_1(ColorFilter_MakeTable, KNativePointer, KInteropBuffer)

KNativePointer impl_ColorFilter_MakeTableARGB(KInteropBuffer a, KInteropBuffer r, KInteropBuffer g, KInteropBuffer b) {
        if (a.data == nullptr || r.data == nullptr || g.data == nullptr || b.data == nullptr ||
                a.length < 256 || r.length < 256 || g.length < 256 || b.length < 256) {
                return nullptr;
        }
        return graphics_register_refptr(SkColorFilters::TableARGB(
            reinterpret_cast<const uint8_t*>(a.data),
            reinterpret_cast<const uint8_t*>(r.data),
            reinterpret_cast<const uint8_t*>(g.data),
            reinterpret_cast<const uint8_t*>(b.data)).release());
}
KOALA_INTEROP_4(ColorFilter_MakeTableARGB, KNativePointer, KInteropBuffer, KInteropBuffer, KInteropBuffer, KInteropBuffer)

KNativePointer impl_ColorFilter_MakeOverdraw(KInt c0, KInt c1, KInt c2, KInt c3, KInt c4, KInt c5) {
    SkColor colors[] = {(SkColor)c0, (SkColor)c1, (SkColor)c2, (SkColor)c3, (SkColor)c4, (SkColor)c5};
    return graphics_register_refptr(SkOverdrawColorFilter::MakeWithSkColors(colors).release());
}
KOALA_INTEROP_DIRECT_6(ColorFilter_MakeOverdraw, KNativePointer, KInt, KInt, KInt, KInt, KInt, KInt)

KNativePointer impl_ColorFilter_GetLuma() {
    return graphics_register_refptr(SkLumaColorFilter::Make().release());
}
KOALA_INTEROP_DIRECT_0(ColorFilter_GetLuma, KNativePointer)
