/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

#include "bridges.h"
#include "common-interop.h"
#include <android/log.h>
#include <cstdint>

#define LOG_TAG "GraphicsAndroidFontMgr"

// Mock FontMgr implementation
// We use simple integer handles as mock pointers

static uintptr_t nextFontMgrHandle = 10000;

// Helper to convert handle to KNativePointer
static inline KNativePointer toHandle(uintptr_t h) {
    return reinterpret_cast<KNativePointer>(h);
}

void deleteFontMgr(KNativePointer handle) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "deleteFontMgr: %p", (void*)handle);
}

KNativePointer impl_FontMgr_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteFontMgr);
}
KOALA_INTEROP_DIRECT_0(FontMgr_GetFinalizer, KNativePointer)

KNativePointer impl_FontMgr_DefaultMgr() {
    KNativePointer handle = toHandle(nextFontMgrHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontMgr_DefaultMgr: %p", (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_0(FontMgr_DefaultMgr, KNativePointer)

KInt impl_FontMgr_GetFamiliesCount(KNativePointer fmPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontMgr_GetFamiliesCount: %p -> 1", (void*)fmPtr);
    return 1;
}
KOALA_INTEROP_DIRECT_1(FontMgr_GetFamiliesCount, KInt, KNativePointer)

KStringPtr impl_FontMgr_GetFamilyName(KNativePointer fmPtr, KInt index) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontMgr_GetFamilyName: %p index=%d -> \"sans-serif\"", (void*)fmPtr, index);
    return KStringPtr("sans-serif");
}
KOALA_INTEROP_2(FontMgr_GetFamilyName, KStringPtr, KNativePointer, KInt)

KNativePointer impl_FontMgr_MakeStyleSet(KNativePointer fmPtr, KInt index) {
    KNativePointer handle = toHandle(nextFontMgrHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontMgr_MakeStyleSet: %p index=%d -> %p", (void*)fmPtr, index, (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_2(FontMgr_MakeStyleSet, KNativePointer, KNativePointer, KInt)

KNativePointer impl_FontMgr_MatchFamily(KNativePointer fmPtr, const KStringPtr& familyName) {
    KNativePointer handle = toHandle(nextFontMgrHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontMgr_MatchFamily: %p family=\"%s\" -> %p", (void*)fmPtr, familyName.c_str(), (void*)handle);
    return handle;
}
KOALA_INTEROP_2(FontMgr_MatchFamily, KNativePointer, KNativePointer, KStringPtr)

KNativePointer impl_FontMgr_MatchFamilyStyle(KNativePointer fmPtr, const KStringPtr& familyName, KInt fontStyleArr[3]) {
    KNativePointer handle = toHandle(nextFontMgrHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontMgr_MatchFamilyStyle: %p family=\"%s\" -> %p", (void*)fmPtr, familyName.c_str(), (void*)handle);
    return handle;
}
KOALA_INTEROP_3(FontMgr_MatchFamilyStyle, KNativePointer, KNativePointer, KStringPtr, KInt*)

KNativePointer impl_FontMgr_MakeFromData(KNativePointer fmPtr, KNativePointer dataPtr, KInt ttcIndex) {
    KNativePointer handle = toHandle(nextFontMgrHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "FontMgr_MakeFromData: %p data=%p ttc=%d -> %p", (void*)fmPtr, (void*)dataPtr, ttcIndex, (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_3(FontMgr_MakeFromData, KNativePointer, KNativePointer, KNativePointer, KInt)
