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
#include <cstring>

// Rosen Drawing NDK Typeface API (drawing_typeface.h):
//   OH_Drawing_TypefaceCreateDefault()
//   OH_Drawing_TypefaceCreateFromFile(path, index)
//   OH_Drawing_TypefaceCreateFromFileWithArguments(path, fontArguments)
//   OH_Drawing_TypefaceCreateFromCurrent(current, fontArguments)
//   OH_Drawing_TypefaceCreateFromStream(memoryStream, index)
//   OH_Drawing_TypefaceDestroy(typeface)
//   OH_Drawing_FontArgumentsCreate/AddVariation/Destroy
//
// Note: No GetFontStyle, IsFixedPitch, GetUnitsPerEm, GetFamilyName in the NDK.

static void deleteTypeface(OH_Drawing_Typeface* typeface) {
    graphics_unregister_ptr(typeface);
    OH_Drawing_TypefaceDestroy(typeface);
}

KNativePointer impl_Typeface_GetFinalizer() {
    return fnPtr<OH_Drawing_Typeface>(&deleteTypeface);
}
KOALA_INTEROP_DIRECT_0(Typeface_GetFinalizer, KNativePointer)

void impl_Typeface_GetFontStyle(KNativePointer tfPtr, KInt outFontStyle[3]) {
    // Original: OH_Drawing_TypefaceGetFontStyle — doesn't exist in NDK
    // Return default values: normal weight, normal width, upright slant
    outFontStyle[0] = 400; // weight
    outFontStyle[1] = 5;   // width (normal)
    outFontStyle[2] = 0;   // slant (upright)
}
KOALA_INTEROP_V2(Typeface_GetFontStyle, KNativePointer, KInt*)

KBoolean impl_Typeface_GetIsFixedPitch(KNativePointer tfPtr) {
    // Original: OH_Drawing_TypefaceIsFixedPitch — doesn't exist in NDK
    return false;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetIsFixedPitch, KBoolean, KNativePointer)

KInt impl_Typeface_GetVariationsCount(KNativePointer tfPtr) {
    return 0;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetVariationsCount, KInt, KNativePointer)

KReturnArray<KInt> impl_Typeface_GetVariations(KNativePointer tfPtr) {
    KInt* returnBuffer = new KInt[1];
    returnBuffer[0] = 0;
    return KReturnArray<KInt> { returnBuffer, 1, [](KInt* ptr) { delete[] ptr; } };
}
KOALA_INTEROP_1(Typeface_GetVariations, KReturnArray<KInt>, KNativePointer)

KInt impl_Typeface_GetVariationAxesCount(KNativePointer tfPtr) {
    return 0;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetVariationAxesCount, KInt, KNativePointer)

KReturnArray<KFloat> impl_Typeface_GetVariationAxes(KNativePointer tfPtr) {
    KFloat* returnBuffer = new KFloat[1];
    returnBuffer[0] = 0.0f;
    return KReturnArray<KFloat> { returnBuffer, 1, [](KFloat* ptr) { delete[] ptr; } };
}
KOALA_INTEROP_1(Typeface_GetVariationAxes, KReturnArray<KFloat>, KNativePointer)

KInt impl_Typeface_GetUniqueId(KNativePointer tfPtr) {
    return static_cast<KInt>(reinterpret_cast<std::uintptr_t>(tfPtr));
}
KOALA_INTEROP_DIRECT_1(Typeface_GetUniqueId, KInt, KNativePointer)

KInt impl_Typeface_Equals(KNativePointer tfPtr, KNativePointer otherPtr) {
    return tfPtr == otherPtr;
}
KOALA_INTEROP_DIRECT_2(Typeface_Equals, KInt, KNativePointer, KNativePointer)

KNativePointer impl_Typeface_MakeDefault() {
    auto* typeface = OH_Drawing_TypefaceCreateDefault();
    return graphics_register_ptr(typeface);
}
KOALA_INTEROP_DIRECT_0(Typeface_MakeDefault, KNativePointer)

KNativePointer impl_Typeface_MakeFromName(const KStringPtr& name, KInt styleValue[3]) {
    auto* typeface = OH_Drawing_TypefaceCreateFromFile(name.c_str(), 0);
    return graphics_register_ptr(typeface);
}
KOALA_INTEROP_2(Typeface_MakeFromName, KNativePointer, KStringPtr, KInt*)

KNativePointer impl_Typeface_MakeFromFile(const KStringPtr& path, KInt index) {
    auto* typeface = OH_Drawing_TypefaceCreateFromFile(path.c_str(), index);
    return graphics_register_ptr(typeface);
}
KOALA_INTEROP_2(Typeface_MakeFromFile, KNativePointer, KStringPtr, KInt)

KNativePointer impl_Typeface_MakeFromData(KNativePointer dataPtr, KInt index) {
    // Rosen doesn't support creating typeface from raw data pointer
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(Typeface_MakeFromData, KNativePointer, KNativePointer, KInt)

KNativePointer impl_Typeface_MakeClone(KNativePointer typefacePtr, KInt* buffArray, KInt collectionIndex) {
    return nullptr;
}
KOALA_INTEROP_3(Typeface_MakeClone, KNativePointer, KNativePointer, KInt*, KInt)

KInteropBuffer impl_Typeface_GetUTF32Glyphs(KNativePointer tfPtr, KInteropBuffer uni) {
    KInt count = uni.length / sizeof(KInt);
    uint16_t* result = new uint16_t[count];
    auto* typeface = graphics_ptr<OH_Drawing_Typeface>(tfPtr);
    for (int i = 0; i < count; i++) {
        result[i] = 0;
    }
    return KInteropBuffer(static_cast<KLong>(count * sizeof(uint16_t)), result);
}
KOALA_INTEROP_2(Typeface_GetUTF32Glyphs, KInteropBuffer, KNativePointer, KInteropBuffer)

KInt impl_Typeface_GetUTF32Glyph(KNativePointer tfPtr, KInt uni) {
    return 0;
}
KOALA_INTEROP_DIRECT_2(Typeface_GetUTF32Glyph, KInt, KNativePointer, KInt)

KInteropBuffer impl_Typeface_GetStringGlyphs(KNativePointer tfPtr, const KStringPtr& text) {
    uint16_t* result = new uint16_t[0];
    return KInteropBuffer(0, result);
}
KOALA_INTEROP_2(Typeface_GetStringGlyphs, KInteropBuffer, KNativePointer, KStringPtr)

KInt impl_Typeface_GetGlyphsCount(KNativePointer tfPtr) {
    return 0;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetGlyphsCount, KInt, KNativePointer)

KInt impl_Typeface_GetTablesCount(KNativePointer tfPtr) {
    return 0;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetTablesCount, KInt, KNativePointer)

KInt impl_Typeface_GetTableTagsCount(KNativePointer tfPtr) {
    return 0;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetTableTagsCount, KInt, KNativePointer)

KInteropBuffer impl_Typeface_GetTableTags(KNativePointer tfPtr) {
    KInt* result = new KInt[0];
    return KInteropBuffer(0, result);
}
KOALA_INTEROP_1(Typeface_GetTableTags, KInteropBuffer, KNativePointer)

KInt impl_Typeface_GetTableSize(KNativePointer tfPtr, KInt tag) {
    return 0;
}
KOALA_INTEROP_DIRECT_2(Typeface_GetTableSize, KInt, KNativePointer, KInt)

KNativePointer impl_Typeface_GetTableData(KNativePointer tfPtr, KInt tag) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(Typeface_GetTableData, KNativePointer, KNativePointer, KInt)

KInt impl_Typeface_GetUnitsPerEm(KNativePointer tfPtr) {
    // Original: OH_Drawing_TypefaceGetUnitsPerEm — doesn't exist in NDK
    return 0;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetUnitsPerEm, KInt, KNativePointer)

KBoolean impl_Typeface_GetIsKerningSupported(KNativePointer tfPtr) {
    return false;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetIsKerningSupported, KBoolean, KNativePointer)

KInteropBuffer impl_Typeface_GetKerningPairAdjustments(KNativePointer tfPtr, KInteropBuffer glyphIds) {
    return KInteropBuffer(0, nullptr);
}
KOALA_INTEROP_2(Typeface_GetKerningPairAdjustments, KInteropBuffer, KNativePointer, KInteropBuffer)

KStringList impl_Typeface_GetFontFamilies(KNativePointer tfPtr) {
    auto* result = new std::vector<KStringPtr>();
    graphics_register_ptr(result);
    return KStringList { result };
}
KOALA_INTEROP_1(Typeface_GetFontFamilies, KStringList, KNativePointer)

KStringPtr impl_Typeface_GetFamilyName(KNativePointer tfPtr) {
    // Original: OH_Drawing_TypefaceGetFamilyName — doesn't exist in NDK
    return KStringPtr("");
}
KOALA_INTEROP_1(Typeface_GetFamilyName, KStringPtr, KNativePointer)

void impl_Typeface_GetBounds(KNativePointer tfPtr, KFloat bounds[4]) {
    bounds[0] = 0;
    bounds[1] = 0;
    bounds[2] = 0;
    bounds[3] = 0;
}
KOALA_INTEROP_V2(Typeface_GetBounds, KNativePointer, KFloat*)
