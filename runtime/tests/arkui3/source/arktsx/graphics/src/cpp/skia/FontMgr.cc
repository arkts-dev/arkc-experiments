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

#include "SkData.h"
#include "SkTypeface.h"
#include "SkFontMgr.h"
#if defined(KOALA_MACOS) || defined(KOALA_IOS)
#include "include/ports/SkFontMgr_mac_ct.h"
#elif defined(KOALA_OHOS)
#include "include/ports/SkFontScanner_FreeType.h"
#include "include/ports/SkFontMgr_directory.h"
#elif defined(KOALA_ANDROID)
#include "include/ports/SkFontScanner_FreeType.h"
#include "include/ports/SkFontMgr_android.h"
#elif defined(KOALA_WINDOWS)
#include "include/ports/SkFontMgr_directory.h"
#include <cstdlib>
#else
#include "include/ports/SkFontScanner_FreeType.h"
#include "include/ports/SkFontMgr_fontconfig.h"
#include <fontconfig/fontconfig.h>
#endif

#include "graphics-interop.h"
#include "RefCnt.h"

KNativePointer impl_FontMgr_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(FontMgr_GetFinalizer, KNativePointer)

KInt impl_FontMgr_GetFamiliesCount(KNativePointer mgrPtr) {
    return graphics_ptr<SkFontMgr>(mgrPtr)->countFamilies();
}
KOALA_INTEROP_DIRECT_1(FontMgr_GetFamiliesCount, KInt, KNativePointer)

KStringPtr impl_FontMgr_GetFamilyName(KNativePointer mgrPtr, KInt index) {
    SkString familyName;
    graphics_ptr<SkFontMgr>(mgrPtr)->getFamilyName(index, &familyName);
    return KStringPtr(familyName.c_str());
}
KOALA_INTEROP_2(FontMgr_GetFamilyName, KStringPtr, KNativePointer, KInt)

KStringList impl_FontMgr_GetFamilyNames(KNativePointer mgrPtr) {
    auto mgr = graphics_ptr<SkFontMgr>(mgrPtr);
    auto* result = new std::vector<KStringPtr>();
    for (int i = 0; i < mgr->countFamilies(); ++i) {
        SkString familyName;
        mgr->getFamilyName(i, &familyName);
        result->emplace_back(familyName.c_str());
    }
    graphics_register_ptr(result);
    return KStringList { result };
}
KOALA_INTEROP_1(FontMgr_GetFamilyNames, KStringList, KNativePointer)

KNativePointer impl_FontMgr_MakeStyleSet(KNativePointer mgrPtr, KInt index) {
    auto styleSet = graphics_ptr<SkFontMgr>(mgrPtr)->createStyleSet(index);
    return graphics_register_refptr(styleSet.release());
}
KOALA_INTEROP_DIRECT_2(FontMgr_MakeStyleSet, KNativePointer, KNativePointer, KInt)

KNativePointer impl_FontMgr_MatchFamily(KNativePointer mgrPtr, const KStringPtr& familyNamePtr) {
    auto styleSet = graphics_ptr<SkFontMgr>(mgrPtr)->matchFamily(familyNamePtr.c_str());
    return graphics_register_refptr(styleSet.release());
}
KOALA_INTEROP_2(FontMgr_MatchFamily, KNativePointer, KNativePointer, KStringPtr)

KNativePointer impl_FontMgr_MatchFamilyStyle(KNativePointer mgrPtr, const KStringPtr& familyNamePtr, KInt fontStyleArr[3]) {
    auto fontStyle = graphics::FontStyle::fromManaged(fontStyleArr);
    auto typeface = graphics_ptr<SkFontMgr>(mgrPtr)->matchFamilyStyle(familyNamePtr.c_str(), fontStyle);
    return graphics_register_refptr(typeface.release());
}
KOALA_INTEROP_3(FontMgr_MatchFamilyStyle, KNativePointer, KNativePointer, KStringPtr, KInt*)

KNativePointer impl_FontMgr_MatchFamilyStyleCharacter(
    KNativePointer mgrPtr,
    const KStringPtr& familyName,
    KInt fontStyleArr[3],
    KStringList bcp47List,
    KInt character
) {
    std::vector<const char*> bcp47;
    if (bcp47List.strings) {
        bcp47.reserve(bcp47List.strings->size());
        for (const auto& str : *(bcp47List.strings)) {
            bcp47.push_back(str.c_str());
        }
    }

    auto fontStyle = graphics::FontStyle::fromManaged(fontStyleArr);
    auto typeface = graphics_ptr<SkFontMgr>(mgrPtr)->matchFamilyStyleCharacter(
      familyName.c_str(),
      fontStyle,
      bcp47.data(),
      static_cast<int>(bcp47.size()),
      character
    );
    return graphics_register_refptr(typeface.release());
}
KOALA_INTEROP_5(FontMgr_MatchFamilyStyleCharacter, KNativePointer, KNativePointer, KStringPtr, KInt*, KStringList, KInt)

KNativePointer impl_FontMgr_MakeFromData(KNativePointer mgrPtr, KNativePointer dataPtr, KInt ttcIndex) {
    auto typeface = graphics_ptr<SkFontMgr>(mgrPtr)->makeFromData(sk_ref_sp(graphics_ptr<SkData>(dataPtr)), ttcIndex);
    return graphics_register_refptr(typeface.release());
}
KOALA_INTEROP_DIRECT_3(FontMgr_MakeFromData, KNativePointer, KNativePointer, KNativePointer, KInt)


static sk_sp<SkFontMgr> getDefaultFontMgr() {
    static sk_sp<SkFontMgr> s_mgr = []() {
#if defined(KOALA_MACOS) || defined(KOALA_IOS)
        // macOS/iOS: use CoreText font manager
        auto mgr = SkFontMgr_New_CoreText(nullptr);
        if (!mgr) {
            mgr = SkFontMgr::RefEmpty();
        }
#elif defined(KOALA_OHOS)
        // OHOS: use directory-based FreeType font manager (no fontconfig)
        auto mgr = SkFontMgr_New_Custom_Directory("/system/fonts");
        if (!mgr) {
            mgr = SkFontMgr::RefEmpty();
        }
#elif defined(KOALA_ANDROID)
        // Android: use the system font manager (parses fonts.xml, handles fallback)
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
        // Linux et al: use fontconfig-based font manager
        auto scanner = SkFontScanner_Make_FreeType();
        auto mgr = SkFontMgr_New_FontConfig(nullptr, std::move(scanner));
        if (!mgr) {
            mgr = SkFontMgr::RefEmpty();
        }
#endif
        return mgr;
    }();
    return s_mgr;
}

KNativePointer impl_FontMgr_GetDefaultMgr() {
    return graphics_register_refptr(sk_ref_sp(getDefaultFontMgr().get()).release());
}
KOALA_INTEROP_0(FontMgr_GetDefaultMgr, KNativePointer)

// TODO Remove duplicated code
KNativePointer impl_FontMgr_DefaultMgr() {
    return graphics_register_refptr(sk_ref_sp(getDefaultFontMgr().get()).release());
}
KOALA_INTEROP_DIRECT_0(FontMgr_DefaultMgr, KNativePointer)
