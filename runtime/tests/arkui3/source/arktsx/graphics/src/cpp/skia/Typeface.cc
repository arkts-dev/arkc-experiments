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

#include <iostream>
#include "SkData.h"
#include "SkFontMgr.h"
#if defined(KOALA_MACOS) || defined(KOALA_IOS)
#include "include/ports/SkFontMgr_mac_ct.h"
#elif defined(KOALA_OHOS)
#include "include/ports/SkFontMgr_directory.h"
#include "SkFontScanner.h"
#elif defined(KOALA_ANDROID)
#include "include/ports/SkFontMgr_android.h"
#include "include/ports/SkFontScanner_FreeType.h"
#elif defined(KOALA_WINDOWS)
#include "include/ports/SkFontMgr_directory.h"
#include <cstdlib>
#else
#include "include/ports/SkFontMgr_fontconfig.h"
#include "include/ports/SkFontScanner_FreeType.h"
#include <fontconfig/fontconfig.h>
#endif
#include "SkTypeface.h"
#include "graphics-interop.h"
#include "RefCnt.h"

KNativePointer impl_Typeface_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(Typeface_GetFinalizer, KNativePointer)

void impl_Typeface_GetFontStyle(KNativePointer tfPtr, KInt outFontStyle[3]) {
    graphics::FontStyle::toManaged(graphics_ptr<SkTypeface>(tfPtr)->fontStyle(), outFontStyle);
}
KOALA_INTEROP_V2(Typeface_GetFontStyle, KNativePointer, KInt*)

KBoolean impl_Typeface_GetIsFixedPitch(KNativePointer tfPtr) {
    return graphics_ptr<SkTypeface>(tfPtr)->isFixedPitch();
}
KOALA_INTEROP_DIRECT_1(Typeface_GetIsFixedPitch, KBoolean, KNativePointer)

KInt impl_Typeface_GetVariationsCount(KNativePointer tfPtr) {
    return graphics_ptr<SkTypeface>(tfPtr)->getVariationDesignPosition(SkSpan<SkFontArguments::VariationPosition::Coordinate>{});
}
KOALA_INTEROP_DIRECT_1(Typeface_GetVariationsCount, KInt, KNativePointer)

KReturnArray<KInt> impl_Typeface_GetVariations(KNativePointer tfPtr) {
    KInt count = graphics_ptr<SkTypeface>(tfPtr)->getVariationDesignPosition(SkSpan<SkFontArguments::VariationPosition::Coordinate>{});

    if (count <= 0) {
        // Return empty array
        KInt* returnBuffer = new KInt[1];
        returnBuffer[0] = 0;
        return KReturnArray<KInt> {
            returnBuffer,
            1,
            [](KInt* ptr) { delete[] ptr; }
        };
    }

    std::vector<SkFontArguments::VariationPosition::Coordinate> coords(count);
    KInt numAxes = graphics_ptr<SkTypeface>(tfPtr)->getVariationDesignPosition(SkSpan<SkFontArguments::VariationPosition::Coordinate>(coords.data(), static_cast<size_t>(count)));

    if (numAxes < 0) {
        numAxes = 0;
    }

    // Allocate: 1 for count + 2 per variation (axis tag + value)
    size_t totalSize = 1 + numAxes * 2;
    KInt* returnBuffer = new KInt[totalSize];
    returnBuffer[0] = numAxes;

    for (int i = 0; i < numAxes; ++i) {
        returnBuffer[1 + i * 2] = static_cast<KInt>(coords[i].axis);
        KInt valueAsInt;
        std::memcpy(&valueAsInt, &(coords[i].value), sizeof(KInt));
        returnBuffer[1 + i * 2 + 1] = valueAsInt;
    }

    return KReturnArray<KInt> {
        returnBuffer,
        totalSize,
        [](KInt* ptr) { delete[] ptr; }
    };
}
KOALA_INTEROP_1(Typeface_GetVariations, KReturnArray<KInt>, KNativePointer)

KInt impl_Typeface_GetVariationAxesCount(KNativePointer tfPtr) {
    return 0; // getVariationDesignParameters removed in m152
}
KOALA_INTEROP_DIRECT_1(Typeface_GetVariationAxesCount, KInt, KNativePointer)

KReturnArray<KFloat> impl_Typeface_GetVariationAxes(KNativePointer tfPtr) {
    // getVariationDesignParameters removed in m152, returning empty
    (void)tfPtr;
    KFloat* returnBuffer = new KFloat[1];
    returnBuffer[0] = 0.0f;
    return KReturnArray<KFloat> {
        returnBuffer,
        1,
        [](KFloat* ptr) { delete[] ptr; }
    };
}
KOALA_INTEROP_1(Typeface_GetVariationAxes, KReturnArray<KFloat>, KNativePointer)

KInt impl_Typeface_GetUniqueId(KNativePointer tfPtr) {
    return static_cast<KInt>(graphics_ptr<SkTypeface>(tfPtr)->uniqueID());
}
KOALA_INTEROP_DIRECT_1(Typeface_GetUniqueId, KInt, KNativePointer)

KInt impl_Typeface_Equals(KNativePointer tfPtr, KNativePointer otherPtr) {
    return SkTypeface::Equal(graphics_ptr<SkTypeface>(tfPtr), graphics_ptr<SkTypeface>(otherPtr));
}
KOALA_INTEROP_DIRECT_2(Typeface_Equals, KInt, KNativePointer, KNativePointer)

KNativePointer impl_Typeface_MakeDefault(){
    // SkTypeface::MakeDefault() was removed in m152; resolve the default
    // typeface through the platform font manager instead.
    return graphics_register_refptr(getDefaultTypeface().release());
}
KOALA_INTEROP_DIRECT_0(Typeface_MakeDefault, KNativePointer)

static sk_sp<SkFontMgr> getDefaultFontMgr() {
    static sk_sp<SkFontMgr> s_mgr = []() {
#if defined(KOALA_MACOS) || defined(KOALA_IOS)
        auto mgr = SkFontMgr_New_CoreText(nullptr);
        if (!mgr) {
            mgr = SkFontMgr::RefEmpty();
        }
#elif defined(KOALA_OHOS)
        auto mgr = SkFontMgr_New_Custom_Directory("/system/fonts");
        if (!mgr) {
            mgr = SkFontMgr::RefEmpty();
        }
#elif defined(KOALA_ANDROID)
        auto mgr = SkFontMgr_New_Android(nullptr, SkFontScanner_Make_FreeType());
        if (!mgr) {
            mgr = SkFontMgr::RefEmpty();
        }
#elif defined(KOALA_WINDOWS)
        // Windows: no fontconfig; scan the system fonts directory
        const char* windir = std::getenv("WINDIR");
        std::string fontsDir = windir ? std::string(windir) + "/Fonts" : "C:/Windows/Fonts";
        auto mgr = SkFontMgr_New_Custom_Directory(fontsDir.c_str());
        if (!mgr) {
            mgr = SkFontMgr::RefEmpty();
        }
#else
        auto mgr = SkFontMgr_New_FontConfig(nullptr, SkFontScanner_Make_FreeType());
        if (!mgr) {
            mgr = SkFontMgr::RefEmpty();
        }
#endif
        return mgr;
    }();
    return s_mgr;
}

KNativePointer impl_Typeface_MakeFromName(const KStringPtr& name, KInt styleValue[3]) {
    auto style = graphics::FontStyle::fromManaged(styleValue);
    auto mgr = getDefaultFontMgr(); return graphics_register_refptr(mgr->legacyMakeTypeface(name.c_str(), style).release());
}
KOALA_INTEROP_2(Typeface_MakeFromName, KNativePointer, KStringPtr, KInt*)

KNativePointer impl_Typeface_MakeFromFile(const KStringPtr& path, KInt index) {
    auto mgr = getDefaultFontMgr(); auto instance = mgr->makeFromFile(path.c_str(), index);
    return graphics_register_refptr(instance.release());
}
KOALA_INTEROP_2(Typeface_MakeFromFile, KNativePointer, KStringPtr, KInt)

KNativePointer impl_Typeface_MakeFromData(KNativePointer dataPtr, KInt index) {
    auto mgr = getDefaultFontMgr(); auto instance = mgr->makeFromData(sk_ref_sp(graphics_ptr<SkData>(dataPtr)), index);
    return graphics_register_refptr(instance.release());
}
KOALA_INTEROP_DIRECT_2(Typeface_MakeFromData, KNativePointer, KNativePointer, KInt)

KNativePointer impl_Typeface_MakeClone(KNativePointer typefacePtr, KInt* buffArray, KInt collectionIndex) {
    KInt varCount = buffArray[0];

    std::vector<SkFontArguments::VariationPosition::Coordinate> coordinates(varCount);
    for (int i = 0; i < varCount; i++) {
        SkFourByteTag axis = static_cast<SkFourByteTag>(buffArray[1 + i * 2]);
        KInt valueAsInt = buffArray[1 + i * 2 + 1];
        float value;
        std::memcpy(&value, &valueAsInt, sizeof(float));
        coordinates[i] = {axis, value};
    }

    SkFontArguments arg = SkFontArguments()
                            .setCollectionIndex(collectionIndex)
                            .setVariationDesignPosition({coordinates.data(), varCount});
    return graphics_register_refptr(graphics_ptr<SkTypeface>(typefacePtr)->makeClone(arg).release());
}
KOALA_INTEROP_3(Typeface_MakeClone, KNativePointer, KNativePointer, KInt*, KInt)

KInteropBuffer impl_Typeface_GetUTF32Glyphs(KNativePointer tfPtr, KInteropBuffer uni) {
    KInt count = uni.length / sizeof(KInt);
    auto* result = new uint16_t[count];
    graphics_ptr<SkTypeface>(tfPtr)->unicharsToGlyphs(
        SkSpan<const SkUnichar>(static_cast<SkUnichar*>(uni.data), static_cast<size_t>(count)),
        SkSpan<SkGlyphID>(static_cast<SkGlyphID*>(result), static_cast<size_t>(count)));
    return KInteropBuffer(static_cast<KLong>(count * sizeof(uint16_t)), result);
}
KOALA_INTEROP_2(Typeface_GetUTF32Glyphs, KInteropBuffer, KNativePointer, KInteropBuffer)

KInt impl_Typeface_GetUTF32Glyph(KNativePointer tfPtr, KInt uni) {
    return graphics_ptr<SkTypeface>(tfPtr)->unicharToGlyph(uni);
}
KOALA_INTEROP_DIRECT_2(Typeface_GetUTF32Glyph, KInt, KNativePointer, KInt)

KInteropBuffer impl_Typeface_GetStringGlyphs(KNativePointer tfPtr, const KStringPtr& text) {
    KInt count = static_cast<KInt>(graphics_ptr<SkTypeface>(tfPtr)->textToGlyphs(text.c_str(), text.length(), SkTextEncoding::kUTF8, SkSpan<SkGlyphID>{}));
    auto* result = new uint16_t[count];
    graphics_ptr<SkTypeface>(tfPtr)->textToGlyphs(text.c_str(), text.length(), SkTextEncoding::kUTF8,
        SkSpan<SkGlyphID>(static_cast<SkGlyphID*>(result), static_cast<size_t>(count)));
    return KInteropBuffer(static_cast<KLong>(count * sizeof(uint16_t)), result);
}
KOALA_INTEROP_2(Typeface_GetStringGlyphs, KInteropBuffer, KNativePointer, KStringPtr)

KInt impl_Typeface_GetGlyphsCount(KNativePointer tfPtr) {
    return graphics_ptr<SkTypeface>(tfPtr)->countGlyphs();
}
KOALA_INTEROP_DIRECT_1(Typeface_GetGlyphsCount, KInt, KNativePointer)

KInt impl_Typeface_GetTablesCount(KNativePointer tfPtr) {
    return graphics_ptr<SkTypeface>(tfPtr)->countTables();
}
KOALA_INTEROP_DIRECT_1(Typeface_GetTablesCount, KInt, KNativePointer)

KInt impl_Typeface_GetTableTagsCount(KNativePointer tfPtr) {
    return graphics_ptr<SkTypeface>(tfPtr)->countTables();
}
KOALA_INTEROP_DIRECT_1(Typeface_GetTableTagsCount, KInt, KNativePointer)

KInteropBuffer impl_Typeface_GetTableTags(KNativePointer tfPtr) {
    // getTableTags was replaced with readTableTags in m152
    KInt count = graphics_ptr<SkTypeface>(tfPtr)->countTables();
    if (count <= 0) {
        return KInteropBuffer(0, nullptr);
    }
    auto* result = new SkFontTableTag[count];
    KInt n = graphics_ptr<SkTypeface>(tfPtr)->readTableTags(
        SkSpan<SkFontTableTag>(result, static_cast<size_t>(count)));
    if (n <= 0) {
        delete[] result;
        return KInteropBuffer(0, nullptr);
    }
    return KInteropBuffer(static_cast<KLong>(n * sizeof(SkFontTableTag)), result);
}
KOALA_INTEROP_1(Typeface_GetTableTags, KInteropBuffer, KNativePointer)

KInt impl_Typeface_GetTableSize(KNativePointer tfPtr, KInt tag) {
    return graphics_ptr<SkTypeface>(tfPtr)->getTableSize(tag);
}
KOALA_INTEROP_DIRECT_2(Typeface_GetTableSize, KInt, KNativePointer, KInt)

KNativePointer impl_Typeface_GetTableData(KNativePointer tfPtr, KInt tag) {
    return graphics_register_ptr(graphics_ptr<SkTypeface>(tfPtr)->copyTableData(tag).release());
}
KOALA_INTEROP_DIRECT_2(Typeface_GetTableData, KNativePointer, KNativePointer, KInt)

KInt impl_Typeface_GetUnitsPerEm(KNativePointer tfPtr) {
    return graphics_ptr<SkTypeface>(tfPtr)->getUnitsPerEm();
}
KOALA_INTEROP_DIRECT_1(Typeface_GetUnitsPerEm, KInt, KNativePointer)

KBoolean impl_Typeface_GetIsKerningSupported(KNativePointer tfPtr) {
    return false; // getKerningPairAdjustments removed in m152
}
KOALA_INTEROP_DIRECT_1(Typeface_GetIsKerningSupported, KBoolean, KNativePointer)

KInteropBuffer impl_Typeface_GetKerningPairAdjustments(KNativePointer tfPtr, KInteropBuffer glyphIds) {
    // getKerningPairAdjustments signature changed in m152 - stub out
    (void)tfPtr;
    (void)glyphIds;
    return KInteropBuffer(0, nullptr);
}
KOALA_INTEROP_2(Typeface_GetKerningPairAdjustments, KInteropBuffer, KNativePointer, KInteropBuffer)

KStringList impl_Typeface_GetFontFamilies(KNativePointer tfPtr) {
    auto iter = graphics_ptr<SkTypeface>(tfPtr)->createFamilyNameIterator();
    SkTypeface::LocalizedString name;
    auto* result = new std::vector<KStringPtr>();

    while (iter->next(&name)) {
        result->emplace_back(name.fString.c_str());
    }

    graphics_register_ptr(result);
    return KStringList { result };
}
KOALA_INTEROP_1(Typeface_GetFontFamilies, KStringList, KNativePointer)

KStringPtr impl_Typeface_GetFamilyName(KNativePointer tfPtr) {
    SkString name;
    graphics_ptr<SkTypeface>(tfPtr)->getFamilyName(&name);
    return KStringPtr(name.c_str());
}
KOALA_INTEROP_1(Typeface_GetFamilyName, KStringPtr, KNativePointer)

void impl_Typeface_GetBounds(KNativePointer tfPtr, KFloat bounds[4]) {
    SkRect b = graphics_ptr<SkTypeface>(tfPtr)->getBounds();
    bounds[0] = b.left();
    bounds[1] = b.top();
    bounds[2] = b.right();
    bounds[3] = b.bottom();
}
KOALA_INTEROP_V2(Typeface_GetBounds, KNativePointer, KFloat*)
