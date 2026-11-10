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

static void deleteFontMgr(OH_Drawing_FontMgr* mgr) {
    graphics_unregister_ptr(mgr);
    OH_Drawing_FontMgrDestroy(mgr);
}

KNativePointer impl_FontMgr_GetFinalizer() {
    return fnPtr<OH_Drawing_FontMgr>(&deleteFontMgr);
}
KOALA_INTEROP_DIRECT_0(FontMgr_GetFinalizer, KNativePointer)

KInt impl_FontMgr_GetFamiliesCount(KNativePointer mgrPtr) {
    return OH_Drawing_FontMgrGetFamilyCount(graphics_ptr<OH_Drawing_FontMgr>(mgrPtr));
}
KOALA_INTEROP_DIRECT_1(FontMgr_GetFamiliesCount, KInt, KNativePointer)

KStringPtr impl_FontMgr_GetFamilyName(KNativePointer mgrPtr, KInt index) {
    char* name = OH_Drawing_FontMgrGetFamilyName(graphics_ptr<OH_Drawing_FontMgr>(mgrPtr), index);
    KStringPtr result(name ? name : "");
    if (name) OH_Drawing_FontMgrDestroyFamilyName(name);
    return result;
}
KOALA_INTEROP_2(FontMgr_GetFamilyName, KStringPtr, KNativePointer, KInt)

KStringList impl_FontMgr_GetFamilyNames(KNativePointer mgrPtr) {
    auto* mgr = graphics_ptr<OH_Drawing_FontMgr>(mgrPtr);
    auto* result = new std::vector<KStringPtr>();
    int count = OH_Drawing_FontMgrGetFamilyCount(mgr);
    for (int i = 0; i < count; i++) {
        char* name = OH_Drawing_FontMgrGetFamilyName(mgr, i);
        result->emplace_back(name ? name : "");
        if (name) OH_Drawing_FontMgrDestroyFamilyName(name);
    }
    graphics_register_ptr(result);
    return KStringList { result };
}
KOALA_INTEROP_1(FontMgr_GetFamilyNames, KStringList, KNativePointer)

KNativePointer impl_FontMgr_MakeStyleSet(KNativePointer mgrPtr, KInt index) {
    auto* mgr = graphics_ptr<OH_Drawing_FontMgr>(mgrPtr);
    auto* styleSet = OH_Drawing_FontMgrCreateFontStyleSet(mgr, index);
    return graphics_register_ptr(styleSet);
}
KOALA_INTEROP_DIRECT_2(FontMgr_MakeStyleSet, KNativePointer, KNativePointer, KInt)

KNativePointer impl_FontMgr_MatchFamily(KNativePointer mgrPtr, const KStringPtr& familyNamePtr) {
    auto* mgr = graphics_ptr<OH_Drawing_FontMgr>(mgrPtr);
    auto* styleSet = OH_Drawing_FontMgrMatchFamily(mgr, familyNamePtr.c_str());
    return graphics_register_ptr(styleSet);
}
KOALA_INTEROP_2(FontMgr_MatchFamily, KNativePointer, KNativePointer, KStringPtr)

KNativePointer impl_FontMgr_MatchFamilyStyle(KNativePointer mgrPtr, const KStringPtr& familyNamePtr, KInt fontStyleArr[3]) {
    auto* mgr = graphics_ptr<OH_Drawing_FontMgr>(mgrPtr);
    OH_Drawing_FontStyleStruct style;
    style.weight = static_cast<OH_Drawing_FontWeight>(fontStyleArr[0]);
    style.width = static_cast<OH_Drawing_FontWidth>(fontStyleArr[1]);
    style.slant = static_cast<OH_Drawing_FontStyle>(fontStyleArr[2]);
    auto* typeface = OH_Drawing_FontMgrMatchFamilyStyle(mgr, familyNamePtr.c_str(), style);
    return graphics_register_ptr(typeface);
}
KOALA_INTEROP_3(FontMgr_MatchFamilyStyle, KNativePointer, KNativePointer, KStringPtr, KInt*)

KNativePointer impl_FontMgr_MatchFamilyStyleCharacter(
    KNativePointer mgrPtr,
    const KStringPtr& familyName,
    KInt fontStyleArr[3],
    KStringList bcp47List,
    KInt character
) {
    auto* mgr = graphics_ptr<OH_Drawing_FontMgr>(mgrPtr);
    OH_Drawing_FontStyleStruct style;
    style.weight = static_cast<OH_Drawing_FontWeight>(fontStyleArr[0]);
    style.width = static_cast<OH_Drawing_FontWidth>(fontStyleArr[1]);
    style.slant = static_cast<OH_Drawing_FontStyle>(fontStyleArr[2]);
    // Build bcp47 array from KStringList
    // Original: bcp47List.ptr — KStringList has `strings` field, not `ptr`
    auto* vec = bcp47List.strings;
    int bcp47Count = vec ? static_cast<int>(vec->size()) : 0;
    const char** bcp47Arr = bcp47Count > 0 ? new const char*[bcp47Count] : nullptr;
    if (bcp47Arr) {
        for (int i = 0; i < bcp47Count; i++) {
            bcp47Arr[i] = (*vec)[i].c_str();
        }
    }
    auto* typeface = OH_Drawing_FontMgrMatchFamilyStyleCharacter(mgr, familyName.c_str(),
        style, bcp47Arr, bcp47Count, character);
    delete[] bcp47Arr;
    return graphics_register_ptr(typeface);
}
KOALA_INTEROP_5(FontMgr_MatchFamilyStyleCharacter, KNativePointer, KNativePointer, KStringPtr, KInt*, KStringList, KInt)

KNativePointer impl_FontMgr_MakeFromData(KNativePointer mgrPtr, KNativePointer dataPtr, KInt ttcIndex) {
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(FontMgr_MakeFromData, KNativePointer, KNativePointer, KNativePointer, KInt)

KNativePointer impl_FontMgr_GetDefaultMgr() {
    auto* mgr = OH_Drawing_FontMgrCreate();
    return graphics_register_ptr(mgr);
}
KOALA_INTEROP_0(FontMgr_GetDefaultMgr, KNativePointer)

KNativePointer impl_FontMgr_DefaultMgr() {
    auto* mgr = OH_Drawing_FontMgrCreate();
    return graphics_register_ptr(mgr);
}
KOALA_INTEROP_DIRECT_0(FontMgr_DefaultMgr, KNativePointer)
