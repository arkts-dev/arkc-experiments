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

static void deleteColorFilter(OH_Drawing_ColorFilter* filter) {
    graphics_unregister_ptr(filter);
    OH_Drawing_ColorFilterDestroy(filter);
}

KNativePointer impl_ColorFilter_GetFinalizer() {
    return fnPtr<OH_Drawing_ColorFilter>(&deleteColorFilter);
}
KOALA_INTEROP_DIRECT_0(ColorFilter_GetFinalizer, KNativePointer)

KInt impl_ColorFilter_FilterColor(KNativePointer filterPtr, KInt color) {
    // Rosen NDK does not expose FilterColor directly.
    // Return the input color unchanged as fallback.
    return color;
}
KOALA_INTEROP_DIRECT_2(ColorFilter_FilterColor, KInt, KNativePointer, KInt)

KBoolean impl_ColorFilter_IsAlphaUnchanged(KNativePointer filterPtr) {
    // Rosen NDK does not expose IsAlphaUnchanged.
    return false;
}
KOALA_INTEROP_DIRECT_1(ColorFilter_IsAlphaUnchanged, KBoolean, KNativePointer)

KBoolean impl_ColorFilter_AsAColorMatrix(KNativePointer filterPtr, KInteropBuffer matrix) {
    // Rosen NDK does not expose AsAColorMatrix query.
    return false;
}
KOALA_INTEROP_2(ColorFilter_AsAColorMatrix, KBoolean, KNativePointer, KInteropBuffer)

KBoolean impl_ColorFilter_AsAColorMode(KNativePointer filterPtr, KInteropBuffer values) {
    // Rosen NDK does not expose AsAColorMode query.
    return false;
}
KOALA_INTEROP_2(ColorFilter_AsAColorMode, KBoolean, KNativePointer, KInteropBuffer)

KNativePointer impl_ColorFilter_MakeComposed(KNativePointer outerPtr, KNativePointer innerPtr) {
    auto* outer = graphics_ptr<OH_Drawing_ColorFilter>(outerPtr);
    auto* inner = graphics_ptr<OH_Drawing_ColorFilter>(innerPtr);
    // OH_Drawing_ColorFilterCreateComposed -> OH_Drawing_ColorFilterCreateCompose
    auto* result = OH_Drawing_ColorFilterCreateCompose(outer, inner);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_2(ColorFilter_MakeComposed, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_ColorFilter_MakeBlend(KInt colorInt, KInt modeInt) {
    auto color = static_cast<uint32_t>(colorInt);
    auto mode = static_cast<OH_Drawing_BlendMode>(modeInt);
    auto* result = OH_Drawing_ColorFilterCreateBlendMode(color, mode);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_2(ColorFilter_MakeBlend, KNativePointer, KInt, KInt)

KNativePointer impl_ColorFilter_MakeMatrix(KInteropBuffer rowMajorData) {
    auto* matrix = reinterpret_cast<KFloat*>(rowMajorData.data);
    auto* result = OH_Drawing_ColorFilterCreateMatrix(matrix);
    return graphics_register_ptr(result);
}
KOALA_INTEROP_1(ColorFilter_MakeMatrix, KNativePointer, KInteropBuffer)

KNativePointer impl_ColorFilter_MakeHSLAMatrix(KFloat rowMajor[20]) {
    // Rosen NDK does not have HSLA matrix color filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_1(ColorFilter_MakeHSLAMatrix, KNativePointer, KFloat*)

KNativePointer impl_ColorFilter_GetLinearToSRGBGamma() {
    auto* result = OH_Drawing_ColorFilterCreateLinearToSrgbGamma();
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_0(ColorFilter_GetLinearToSRGBGamma, KNativePointer)

KNativePointer impl_ColorFilter_GetSRGBToLinearGamma() {
    auto* result = OH_Drawing_ColorFilterCreateSrgbGammaToLinear();
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_0(ColorFilter_GetSRGBToLinearGamma, KNativePointer)

KNativePointer impl_ColorFilter_MakeLerp(KFloat t, KNativePointer dstPtr, KNativePointer srcPtr) {
    // Rosen NDK does not have lerp color filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(ColorFilter_MakeLerp, KNativePointer, KFloat, KNativePointer, KNativePointer)

KNativePointer impl_ColorFilter_MakeLighting(KInt mul, KInt add) {
    // Rosen NDK does not have lighting color filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(ColorFilter_MakeLighting, KNativePointer, KInt, KInt)

KNativePointer impl_ColorFilter_MakeHighContrast(KBoolean grayscale, KInt inversionModeInt, KFloat contrast) {
    // Rosen NDK does not have high contrast color filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(ColorFilter_MakeHighContrast, KNativePointer, KBoolean, KInt, KFloat)

KNativePointer impl_ColorFilter_MakeTable(KInteropBuffer table) {
    // Rosen NDK does not have table color filter; return nullptr.
    if (table.data == nullptr || table.length < 256) {
        return nullptr;
    }
    return nullptr;
}
KOALA_INTEROP_1(ColorFilter_MakeTable, KNativePointer, KInteropBuffer)

KNativePointer impl_ColorFilter_MakeTableARGB(KInteropBuffer a, KInteropBuffer r, KInteropBuffer g, KInteropBuffer b) {
    // Rosen NDK does not have ARGB table color filter; return nullptr.
    if (a.data == nullptr || r.data == nullptr || g.data == nullptr || b.data == nullptr ||
            a.length < 256 || r.length < 256 || g.length < 256 || b.length < 256) {
        return nullptr;
    }
    return nullptr;
}
KOALA_INTEROP_4(ColorFilter_MakeTableARGB, KNativePointer, KInteropBuffer, KInteropBuffer, KInteropBuffer, KInteropBuffer)

KNativePointer impl_ColorFilter_MakeOverdraw(KInt c0, KInt c1, KInt c2, KInt c3, KInt c4, KInt c5) {
    // Rosen NDK does not have overdraw color filter; return nullptr.
    return nullptr;
}
KOALA_INTEROP_DIRECT_6(ColorFilter_MakeOverdraw, KNativePointer, KInt, KInt, KInt, KInt, KInt, KInt)

KNativePointer impl_ColorFilter_GetLuma() {
    auto* result = OH_Drawing_ColorFilterCreateLuma();
    return graphics_register_ptr(result);
}
KOALA_INTEROP_DIRECT_0(ColorFilter_GetLuma, KNativePointer)
