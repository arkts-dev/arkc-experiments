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

#define LOG_TAG "GraphicsAndroidTypeface"

// Mock Typeface implementation
// We use simple integer handles as mock pointers

static uintptr_t nextTypefaceHandle = 11000;

// Helper to convert handle to KNativePointer
static inline KNativePointer toHandle(uintptr_t h) {
    return reinterpret_cast<KNativePointer>(h);
}

void deleteTypeface(KNativePointer handle) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "deleteTypeface: %p", (void*)handle);
}

KNativePointer impl_Typeface_GetFinalizer() {
    return reinterpret_cast<KNativePointer>(&deleteTypeface);
}
KOALA_INTEROP_DIRECT_0(Typeface_GetFinalizer, KNativePointer)

void impl_Typeface_GetFontStyle(KNativePointer tfPtr, KInt outFontStyle[3]) {
    outFontStyle[0] = 0; // weight
    outFontStyle[1] = 5; // width
    outFontStyle[2] = 0; // slant
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetFontStyle: %p -> [0,5,0]", (void*)tfPtr);
}
KOALA_INTEROP_V2(Typeface_GetFontStyle, KNativePointer, KInt*)

KBoolean impl_Typeface_GetIsFixedPitch(KNativePointer tfPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetIsFixedPitch: %p -> false", (void*)tfPtr);
    return 0; // false
}
KOALA_INTEROP_DIRECT_1(Typeface_GetIsFixedPitch, KBoolean, KNativePointer)

KInt impl_Typeface_GetVariationsCount(KNativePointer tfPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetVariationsCount: %p -> 0", (void*)tfPtr);
    return 0;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetVariationsCount, KInt, KNativePointer)

KInt impl_Typeface_GetVariationAxesCount(KNativePointer tfPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetVariationAxesCount: %p -> 0", (void*)tfPtr);
    return 0;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetVariationAxesCount, KInt, KNativePointer)

KInt impl_Typeface_GetUniqueId(KNativePointer tfPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetUniqueId: %p -> 0", (void*)tfPtr);
    return 0;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetUniqueId, KInt, KNativePointer)

KInt impl_Typeface_Equals(KNativePointer tfPtr, KNativePointer otherPtr) {
    return tfPtr == otherPtr;
}
KOALA_INTEROP_DIRECT_2(Typeface_Equals, KInt, KNativePointer, KNativePointer)

KNativePointer impl_Typeface_MakeDefault() {
    KNativePointer handle = toHandle(nextTypefaceHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_MakeDefault: %p", (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_0(Typeface_MakeDefault, KNativePointer)

KNativePointer impl_Typeface_MakeFromName(const KStringPtr& name, KInt styleValue[3]) {
    KNativePointer handle = toHandle(nextTypefaceHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_MakeFromName: name=\"%s\" -> %p", name.c_str(), (void*)handle);
    return handle;
}
KOALA_INTEROP_2(Typeface_MakeFromName, KNativePointer, KStringPtr, KInt*)

KNativePointer impl_Typeface_MakeFromFile(const KStringPtr& path, KInt index) {
    KNativePointer handle = toHandle(nextTypefaceHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_MakeFromFile: path=\"%s\" index=%d -> %p", path.c_str(), index, (void*)handle);
    return handle;
}
KOALA_INTEROP_2(Typeface_MakeFromFile, KNativePointer, KStringPtr, KInt)

KNativePointer impl_Typeface_MakeFromData(KNativePointer dataPtr, KInt index) {
    KNativePointer handle = toHandle(nextTypefaceHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_MakeFromData: data=%p index=%d -> %p", (void*)dataPtr, index, (void*)handle);
    return handle;
}
KOALA_INTEROP_DIRECT_2(Typeface_MakeFromData, KNativePointer, KNativePointer, KInt)

KNativePointer impl_Typeface_MakeClone(KNativePointer typefacePtr, KInt* buffArray, KInt collectionIndex) {
    KNativePointer handle = toHandle(nextTypefaceHandle++);
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_MakeClone: %p -> %p", (void*)typefacePtr, (void*)handle);
    return handle;
}
KOALA_INTEROP_3(Typeface_MakeClone, KNativePointer, KNativePointer, KInt*, KInt)

KInt impl_Typeface_GetUTF32Glyph(KNativePointer tfPtr, KInt uni) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetUTF32Glyph: %p uni=%d -> 0", (void*)tfPtr, uni);
    return 0; // glyph 0
}
KOALA_INTEROP_DIRECT_2(Typeface_GetUTF32Glyph, KInt, KNativePointer, KInt)

KInt impl_Typeface_GetGlyphsCount(KNativePointer tfPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetGlyphsCount: %p -> 0", (void*)tfPtr);
    return 0;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetGlyphsCount, KInt, KNativePointer)

KInt impl_Typeface_GetTablesCount(KNativePointer tfPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetTablesCount: %p -> 0", (void*)tfPtr);
    return 0;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetTablesCount, KInt, KNativePointer)

KInt impl_Typeface_GetTableTagsCount(KNativePointer tfPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetTableTagsCount: %p -> 0", (void*)tfPtr);
    return 0;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetTableTagsCount, KInt, KNativePointer)

KInt impl_Typeface_GetUnitsPerEm(KNativePointer tfPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetUnitsPerEm: %p -> 1000", (void*)tfPtr);
    return 1000;
}
KOALA_INTEROP_DIRECT_1(Typeface_GetUnitsPerEm, KInt, KNativePointer)

KBoolean impl_Typeface_GetIsKerningSupported(KNativePointer tfPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetIsKerningSupported: %p -> false", (void*)tfPtr);
    return 0; // false
}
KOALA_INTEROP_DIRECT_1(Typeface_GetIsKerningSupported, KBoolean, KNativePointer)

KStringPtr impl_Typeface_GetFamilyName(KNativePointer tfPtr) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetFamilyName: %p -> \"sans-serif\"", (void*)tfPtr);
    return KStringPtr("sans-serif");
}
KOALA_INTEROP_1(Typeface_GetFamilyName, KStringPtr, KNativePointer)

void impl_Typeface_GetBounds(KNativePointer tfPtr, KFloat returnBuffer[4]) {
    returnBuffer[0] = 0.0f;
    returnBuffer[1] = 0.0f;
    returnBuffer[2] = 100.0f;
    returnBuffer[3] = 100.0f;
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetBounds: %p -> [0,0,100,100]", (void*)tfPtr);
}
KOALA_INTEROP_V2(Typeface_GetBounds, KNativePointer, KFloat*)

KInt impl_Typeface_GetTableSize(KNativePointer tfPtr, KInt tag) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetTableSize: %p tag=%d -> 0", (void*)tfPtr, tag);
    return 0;
}
KOALA_INTEROP_DIRECT_2(Typeface_GetTableSize, KInt, KNativePointer, KInt)

KNativePointer impl_Typeface_GetTableData(KNativePointer tfPtr, KInt tag) {
    __android_log_print(ANDROID_LOG_INFO, LOG_TAG, "Typeface_GetTableData: %p tag=%d -> nullptr", (void*)tfPtr, tag);
    return 0; // nullptr
}
KOALA_INTEROP_DIRECT_2(Typeface_GetTableData, KNativePointer, KNativePointer, KInt)
