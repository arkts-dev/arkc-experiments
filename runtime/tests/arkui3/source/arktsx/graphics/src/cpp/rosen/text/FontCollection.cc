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

#include "rosen-interop.h"

static int BOGUS_VALUE = 0;

static void deleteFontCollection(void* instance) {}

KNativePointer impl_paragraph_FontCollection_GetFinalizer() {
    return fnPtr<void>(&deleteFontCollection);
}
KOALA_INTEROP_DIRECT_0(paragraph_FontCollection_GetFinalizer, KNativePointer)

KNativePointer impl_paragraph_FontCollection_Make() {
    return &BOGUS_VALUE;
}
KOALA_INTEROP_DIRECT_0(paragraph_FontCollection_Make, KNativePointer)

KInt impl_paragraph_FontCollection_GetFontManagersCount(KNativePointer fcPtr) {
    return 1;
}
KOALA_INTEROP_DIRECT_1(paragraph_FontCollection_GetFontManagersCount, KInt, KNativePointer)

void impl_paragraph_FontCollection_SetAssetFontManager(KNativePointer fcPtr, KNativePointer fontManagerPtr) {
    LOGI("OHOS Rosen, FontCollection_SetAssetFontManager is not supported");
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetAssetFontManager, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_SetDynamicFontManager(KNativePointer fcPtr, KNativePointer fontManagerPtr) {
    LOGI("OHOS Rosen, FontCollection_SetDynamicFontManager is not supported");
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetDynamicFontManager, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_SetTestFontManager(KNativePointer fcPtr, KNativePointer fontManagerPtr) {
    LOGI("OHOS Rosen, FontCollection_SetTestFontManager is not supported");
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetTestFontManager, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_SetDefaultFontManager(KNativePointer fcPtr, KNativePointer fontManagerPtr,
                                                            const KStringPtr& defaultFamilyNameStr) {
    LOGI("OHOS Rosen, FontCollection_SetDefaultFontManager is not supported");
}
KOALA_INTEROP_V3(paragraph_FontCollection_SetDefaultFontManager, KNativePointer, KNativePointer, KStringPtr)

void impl_paragraph_FontCollection_SetDefaultFontManager_(KNativePointer fcPtr, KNativePointer fontManagerPtr) {
    LOGI("OHOS Rosen, FontCollection_SetDefaultFontManager is not supported");
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetDefaultFontManager_, KNativePointer, KNativePointer)

KNativePointer impl_paragraph_FontCollection_GetFallbackManager(KNativePointer fcPtr) {
    return graphics_register_ptr(OH_Drawing_FontMgrCreate());
}
KOALA_INTEROP_DIRECT_1(paragraph_FontCollection_GetFallbackManager, KNativePointer, KNativePointer)

KNativePointer impl_paragraph_FontCollection_FindTypefaces(KNativePointer fcPtr, KStringList familyNamesArray, KInt fontStyle[3]) {
    LOGI("OHOS Rosen, FontCollection_FindTypefaces is not supported");
    return nullptr;
}
KOALA_INTEROP_3(paragraph_FontCollection_FindTypefaces, KNativePointer, KNativePointer, KStringList, KInt*)

KNativePointer impl_paragraph_FontCollection_DefaultFallbackChar(KNativePointer fcPtr, KInt unicode, KInt fontStyle[3], const KStringPtr& locale) {
    LOGI("OHOS Rosen, FontCollection_DefaultFallbackChar is not supported, returning nullptr");
    return nullptr;
}
KOALA_INTEROP_4(paragraph_FontCollection_DefaultFallbackChar, KNativePointer, KNativePointer, KInt, KInt*, KStringPtr)

KNativePointer impl_paragraph_FontCollection_DefaultFallback(KNativePointer fcPtr) {
    LOGI("OHOS Rosen, FontCollection_DefaultFallback is not supported, returning nullptr");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(paragraph_FontCollection_DefaultFallback, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_SetEnableFallback(KNativePointer fcPtr, KBoolean value) {
    LOGI("OHOS Rosen, FontCollection_SetEnableFallback is not supported");
}
KOALA_INTEROP_DIRECT_V2(paragraph_FontCollection_SetEnableFallback, KNativePointer, KBoolean)

KNativePointer impl_paragraph_FontCollection_GetParagraphCache(KNativePointer fcPtr) {
    LOGI("OHOS Rosen, FontCollection_GetParagraphCache is not supported");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(paragraph_FontCollection_GetParagraphCache, KNativePointer, KNativePointer)

void impl_paragraph_FontCollection_ClearCaches(KNativePointer fcPtr) {
    LOGI("OHOS Rosen, FontCollection_ClearCaches is not supported");
}
KOALA_INTEROP_DIRECT_V1(paragraph_FontCollection_ClearCaches, KNativePointer)
