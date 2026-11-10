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

#include <memory>
#include "SkRefCnt.h"
#include "FontCollection.h"

#include "graphics-interop.h"
#include "RefCnt.h"


using namespace skia::textlayout;


KNativePointer impl_paragraph_FontCollection_GetFinalizer() {
    return impl_RefCnt_getFinalizer();
}
KOALA_INTEROP_DIRECT_0(paragraph_FontCollection_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_FontCollection_Make() {
    auto fc = new FontCollection();
    return graphics_register_ptr(fc);
}
KOALA_INTEROP_DIRECT_0(paragraph_FontCollection_Make, KNativePointer)

KInt impl_paragraph_FontCollection_GetFontManagersCount(KNativePointer fcPtr) {
    return graphics_ptr<FontCollection>(fcPtr)->getFontManagersCount();
}
KOALA_INTEROP_DIRECT_1(paragraph_FontCollection_GetFontManagersCount, KInt, KNativePointer)

void impl_paragraph_FontCollection_SetAssetFontManager(KNativePointer fcPtr, KNativePointer fontManagerPtr) {
    graphics_ptr<FontCollection>(fcPtr)->setAssetFontManager(sk_ref_sp(graphics_ptr<SkFontMgr>(fontManagerPtr)));
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetAssetFontManager, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_SetDynamicFontManager(KNativePointer fcPtr, KNativePointer fontManagerPtr) {
    graphics_ptr<FontCollection>(fcPtr)->setDynamicFontManager(sk_ref_sp(graphics_ptr<SkFontMgr>(fontManagerPtr)));
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetDynamicFontManager, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_SetTestFontManager(KNativePointer fcPtr, KNativePointer fontManagerPtr) {
    graphics_ptr<FontCollection>(fcPtr)->setTestFontManager(sk_ref_sp(graphics_ptr<SkFontMgr>(fontManagerPtr)));
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetTestFontManager, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_SetDefaultFontManager(KNativePointer fcPtr, KNativePointer fontManagerPtr,
                                                                   const KStringPtr& defaultFamilyNameStr) {
    if (defaultFamilyNameStr.isNull()) {
        graphics_ptr<FontCollection>(fcPtr)->setDefaultFontManager(sk_ref_sp(graphics_ptr<SkFontMgr>(fontManagerPtr)));
    } else {
        graphics_ptr<FontCollection>(fcPtr)->setDefaultFontManager(sk_ref_sp(graphics_ptr<SkFontMgr>(fontManagerPtr)), defaultFamilyNameStr.c_str());
    }
}
KOALA_INTEROP_V3(paragraph_FontCollection_SetDefaultFontManager, KNativePointer, KNativePointer, KStringPtr)

void impl_paragraph_FontCollection_SetDefaultFontManager_(KNativePointer fcPtr, KNativePointer fontManagerPtr) {
    graphics_ptr<FontCollection>(fcPtr)->setDefaultFontManager(sk_ref_sp(graphics_ptr<SkFontMgr>(fontManagerPtr)));
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetDefaultFontManager_, KNativePointer, KNativePointer)

KNativePointer impl_paragraph_FontCollection_GetFallbackManager(KNativePointer fcPtr) {
    return graphics_register_refptr(graphics_ptr<FontCollection>(fcPtr)->getFallbackManager().release());
}
KOALA_INTEROP_DIRECT_1(paragraph_FontCollection_GetFallbackManager, KNativePointer, KNativePointer)

KNativePointer impl_paragraph_FontCollection_FindTypefaces(KNativePointer fcPtr, KStringList familyNamesArray, KInt fontStyle[3]) {
    auto found = graphics_ptr<FontCollection>(fcPtr)->findTypefaces(skoalaStringVector(familyNamesArray), graphics::FontStyle::fromManaged(fontStyle));
    auto res = new std::vector<KNativePointer>();
    for (auto& f : found)
        res->push_back(graphics_register_refptr(f.release()));

    return graphics_register_ptr(res);
}
KOALA_INTEROP_3(paragraph_FontCollection_FindTypefaces, KNativePointer, KNativePointer, KStringList, KInt*)

KNativePointer impl_paragraph_FontCollection_DefaultFallbackChar(KNativePointer fcPtr, KInt unicode, KInt fontStyle[3], const KStringPtr& locale) {
    std::vector<SkString> families;
    return graphics_register_refptr(graphics_ptr<FontCollection>(fcPtr)->defaultFallback(unicode, families, graphics::FontStyle::fromManaged(fontStyle), SkString(locale.c_str()), std::nullopt).release());
}
KOALA_INTEROP_4(paragraph_FontCollection_DefaultFallbackChar, KNativePointer, KNativePointer, KInt, KInt*, KStringPtr)

KNativePointer impl_paragraph_FontCollection_DefaultFallback(KNativePointer fcPtr) {
    return graphics_register_refptr(graphics_ptr<FontCollection>(fcPtr)->defaultFallback().release());
}
KOALA_INTEROP_DIRECT_1(paragraph_FontCollection_DefaultFallback, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_SetEnableFallback(KNativePointer fcPtr, KBoolean value) {
    if (value) {
        graphics_ptr<FontCollection>(fcPtr)->enableFontFallback();
    } else {
        graphics_ptr<FontCollection>(fcPtr)->disableFontFallback();
    }
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetEnableFallback, KNativePointer, KBoolean)

KNativePointer impl_paragraph_FontCollection_GetParagraphCache(KNativePointer fcPtr) {
    return graphics_register_ptr(graphics_ptr<FontCollection>(fcPtr)->getParagraphCache());
}
KOALA_INTEROP_DIRECT_1(paragraph_FontCollection_GetParagraphCache, KNativePointer, KNativePointer)

// Drops the per-(families, style) typeface resolution cache (and the shaper
// caches). Needed after registering faces into an asset font manager: a
// lookup that ran before the registration is cached and would keep serving
// the pre-registration match forever.
void impl_paragraph_FontCollection_ClearCaches(KNativePointer fcPtr) {
    graphics_ptr<FontCollection>(fcPtr)->clearCaches();
}
KOALA_INTEROP_DIRECT_V1(paragraph_FontCollection_ClearCaches, KNativePointer)
