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

#include "bridges.h"
#include "common-interop.h"
#include <android/log.h>

#define LOG_TAG "GraphicsAndroidTextBlob"

KNativePointer impl_TextBlob_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(TextBlob_GetFinalizer, KNativePointer)

void impl_TextBlob_GetBounds(KNativePointer textBlobPtr, KFloat resultFloats[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetBounds");
    resultFloats[0] = 0.0f; resultFloats[1] = 0.0f; resultFloats[2] = 0.0f; resultFloats[3] = 0.0f;
}
KOALA_INTEROP_V2(TextBlob_GetBounds, KNativePointer, KFloat*)

KInt impl_TextBlob_GetUniqueId(KNativePointer textBlobPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetUniqueId");
    return 0;
}
KOALA_INTEROP_DIRECT_1(TextBlob_GetUniqueId, KInt, KNativePointer)

KInt impl_TextBlob_GetInterceptsLength(KNativePointer textBlob, KFloat lower, KFloat upper, KNativePointer paint) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetInterceptsLength");
    return 0;
}
KOALA_INTEROP_DIRECT_4(TextBlob_GetInterceptsLength, KInt, KNativePointer, KFloat, KFloat, KNativePointer)

KInteropBuffer impl_TextBlob_GetIntercepts(KNativePointer textBlob, KFloat lower, KFloat upper, KNativePointer paint) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetIntercepts");
    return KInteropBuffer(0, nullptr);
}
KOALA_INTEROP_4(TextBlob_GetIntercepts, KInteropBuffer, KNativePointer, KFloat, KFloat, KNativePointer)

KNativePointer impl_TextBlob_MakeFromString(const KStringPtr& str, KNativePointer fontPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_MakeFromString");
    return nullptr;
}
KOALA_INTEROP_2(TextBlob_MakeFromString, KNativePointer, KStringPtr, KNativePointer)

KNativePointer impl_TextBlob_MakeFromPosH(KInteropBuffer glyphs, KInteropBuffer xpos, KFloat ypos, KNativePointer fontPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_MakeFromPosH");
    return nullptr;
}
KOALA_INTEROP_4(TextBlob_MakeFromPosH, KNativePointer, KInteropBuffer, KInteropBuffer, KFloat, KNativePointer)

KNativePointer impl_TextBlob_MakeFromPos(KInteropBuffer glyphs, KInteropBuffer positions, KNativePointer fontPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_MakeFromPos");
    return nullptr;
}
KOALA_INTEROP_3(TextBlob_MakeFromPos, KNativePointer, KInteropBuffer, KInteropBuffer, KNativePointer)

KNativePointer impl_TextBlob_MakeFromRSXform(KInteropBuffer glyphs, KInteropBuffer xform, KNativePointer fontPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_MakeFromRSXform");
    return nullptr;
}
KOALA_INTEROP_3(TextBlob_MakeFromRSXform, KNativePointer, KInteropBuffer, KInteropBuffer, KNativePointer)

KNativePointer impl_TextBlob_SerializeToData(KNativePointer textBlobPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_SerializeToData");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(TextBlob_SerializeToData, KNativePointer, KNativePointer)

KNativePointer impl_TextBlob_MakeFromData(KNativePointer dataPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_MakeFromData");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(TextBlob_MakeFromData, KNativePointer, KNativePointer)

KInt impl_TextBlob_GetGlyphsLength(KNativePointer textBlobPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetGlyphsLength");
    return 0;
}
KOALA_INTEROP_DIRECT_1(TextBlob_GetGlyphsLength, KInt, KNativePointer)

KInteropBuffer impl_TextBlob_GetGlyphs(KNativePointer textBlobPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetGlyphs");
    return KInteropBuffer(0, nullptr);
}
KOALA_INTEROP_1(TextBlob_GetGlyphs, KInteropBuffer, KNativePointer)

KInt impl_TextBlob_GetPositionsLength(KNativePointer textBlobPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetPositionsLength");
    return 0;
}
KOALA_INTEROP_DIRECT_1(TextBlob_GetPositionsLength, KInt, KNativePointer)

KInteropBuffer impl_TextBlob_GetPositions(KNativePointer textBlobPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetPositions");
    return KInteropBuffer(0, nullptr);
}
KOALA_INTEROP_1(TextBlob_GetPositions, KInteropBuffer, KNativePointer)

KInt impl_TextBlob_GetClustersLength(KNativePointer textBlobPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetClustersLength");
    return 0;
}
KOALA_INTEROP_DIRECT_1(TextBlob_GetClustersLength, KInt, KNativePointer)

KBoolean impl_TextBlob_GetClusters(KNativePointer textBlobPtr, KInt* clusters) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetClusters");
    return 0;
}
KOALA_INTEROP_2(TextBlob_GetClusters, KBoolean, KNativePointer, KInt*)

KBoolean impl_TextBlob_GetTightBounds(KNativePointer textBlobPtr, KFloat resultArray[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetTightBounds");
    return 0;
}
KOALA_INTEROP_2(TextBlob_GetTightBounds, KBoolean, KNativePointer, KFloat*)

KBoolean impl_TextBlob_GetBlockBounds(KNativePointer textBlobPtr, KFloat resultArray[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetBlockBounds");
    return 0;
}
KOALA_INTEROP_2(TextBlob_GetBlockBounds, KBoolean, KNativePointer, KFloat*)

KBoolean impl_TextBlob_GetFirstBaseline(KNativePointer textBlobPtr, KFloat resultArray[1]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetFirstBaseline");
    return 0;
}
KOALA_INTEROP_2(TextBlob_GetFirstBaseline, KBoolean, KNativePointer, KFloat*)

KBoolean impl_TextBlob_GetLastBaseline(KNativePointer textBlobPtr, KFloat resultArray[1]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlob_GetLastBaseline");
    return 0;
}
KOALA_INTEROP_2(TextBlob_GetLastBaseline, KBoolean, KNativePointer, KFloat*)
