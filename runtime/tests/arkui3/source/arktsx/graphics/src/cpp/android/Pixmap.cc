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

#define LOG_TAG "GraphicsAndroidPixmap"

KNativePointer impl_Pixmap_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(Pixmap_GetFinalizer, KNativePointer)

KNativePointer impl_Pixmap_MakeNull() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_MakeNull");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(Pixmap_MakeNull, KNativePointer)

KNativePointer impl_Pixmap_Make(KInt width, KInt height, KInt colorType, KInt alphaType, KNativePointer colorSpacePtr, KInteropBuffer dataPtr, KInt rowBytes) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_Make");
    return nullptr;
}
KOALA_INTEROP_7(Pixmap_Make, KNativePointer, KInt, KInt, KInt, KInt, KNativePointer, KInteropBuffer, KInt)

void impl_Pixmap_Reset(KNativePointer pixmapPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_Reset");
}
KOALA_INTEROP_DIRECT_V1(Pixmap_Reset, KNativePointer)

void impl_Pixmap_ResetWithInfo(KNativePointer pixmapPtr, KInt imageInfoInts[6], KInteropBuffer pixelsBuffer, KInt rowBytes) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_ResetWithInfo");
}
KOALA_INTEROP_V4(Pixmap_ResetWithInfo, KNativePointer, KInt*, KInteropBuffer, KInt)

void impl_Pixmap_SetColorSpace(KNativePointer pixmapPtr, KNativePointer colorSpacePtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_SetColorSpace");
}
KOALA_INTEROP_DIRECT_V2(Pixmap_SetColorSpace, KNativePointer, KNativePointer)

KBoolean impl_Pixmap_ExtractSubset(KNativePointer pixmapPtr, KNativePointer subsetPtr, KInt rectInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_ExtractSubset");
    return 0;
}
KOALA_INTEROP_3(Pixmap_ExtractSubset, KBoolean, KNativePointer, KNativePointer, KInt*)

void impl_Pixmap_GetInfo(KNativePointer pixmapPtr, KInt imageInfoResult[6]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_GetInfo");
    for (int i = 0; i < 6; i++) imageInfoResult[i] = 0;
}
KOALA_INTEROP_V2(Pixmap_GetInfo, KNativePointer, KInt*)

KInt impl_Pixmap_GetRowBytes(KNativePointer pixmapPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_GetRowBytes");
    return 0;
}
KOALA_INTEROP_DIRECT_1(Pixmap_GetRowBytes, KInt, KNativePointer)

KNativePointer impl_Pixmap_GetAddr(KNativePointer pixmapPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_GetAddr");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Pixmap_GetAddr, KNativePointer, KNativePointer)

KInt impl_Pixmap_GetRowBytesAsPixels(KNativePointer pixmapPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_GetRowBytesAsPixels");
    return 0;
}
KOALA_INTEROP_DIRECT_1(Pixmap_GetRowBytesAsPixels, KInt, KNativePointer)

KInt impl_Pixmap_ComputeByteSize(KNativePointer pixmapPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_ComputeByteSize");
    return 0;
}
KOALA_INTEROP_DIRECT_1(Pixmap_ComputeByteSize, KInt, KNativePointer)

KBoolean impl_Pixmap_ComputeIsOpaque(KNativePointer pixmapPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_ComputeIsOpaque");
    return 0;
}
KOALA_INTEROP_DIRECT_1(Pixmap_ComputeIsOpaque, KBoolean, KNativePointer)

KInt impl_Pixmap_GetColor(KNativePointer pixmapPtr, KInt x, KInt y) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_GetColor");
    return 0;
}
KOALA_INTEROP_DIRECT_3(Pixmap_GetColor, KInt, KNativePointer, KInt, KInt)

KFloat impl_Pixmap_GetAlphaF(KNativePointer pixmapPtr, KInt x, KInt y) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_GetAlphaF");
    return 0.0f;
}
KOALA_INTEROP_DIRECT_3(Pixmap_GetAlphaF, KFloat, KNativePointer, KInt, KInt)

KNativePointer impl_Pixmap_GetAddrAt(KNativePointer pixmapPtr, KInt x, KInt y) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_GetAddrAt");
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(Pixmap_GetAddrAt, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Pixmap_ReadPixels(KNativePointer pixmapPtr, KInt imageInfoInts[6], KInteropBuffer dstPixelsBuffer, KInt rowBytes) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_ReadPixels");
    return 0;
}
KOALA_INTEROP_4(Pixmap_ReadPixels, KBoolean, KNativePointer, KInt*, KInteropBuffer, KInt)

KBoolean impl_Pixmap_ReadPixelsFromPoint(KNativePointer pixmapPtr, KInt imageInfoInts[6], KInteropBuffer dstPixelsBuffer, KInt rowBytes, KInt srcX, KInt srcY) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_ReadPixelsFromPoint");
    return 0;
}
KOALA_INTEROP_6(Pixmap_ReadPixelsFromPoint, KBoolean, KNativePointer, KInt*, KInteropBuffer, KInt, KInt, KInt)

KBoolean impl_Pixmap_ReadPixelsToPixmap(KNativePointer pixmapPtr, KNativePointer dstPixmapPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_ReadPixelsToPixmap");
    return 0;
}
KOALA_INTEROP_DIRECT_2(Pixmap_ReadPixelsToPixmap, KBoolean, KNativePointer, KNativePointer)

KBoolean impl_Pixmap_ReadPixelsToPixmapFromPoint(KNativePointer pixmapPtr, KNativePointer dstPixmapPtr, KInt srcX, KInt srcY) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_ReadPixelsToPixmapFromPoint");
    return 0;
}
KOALA_INTEROP_DIRECT_4(Pixmap_ReadPixelsToPixmapFromPoint, KBoolean, KNativePointer, KNativePointer, KInt, KInt)

KBoolean impl_Pixmap_ScalePixels(KNativePointer pixmapPtr, KNativePointer dstPixmapPtr, KFloat samplingOptionsFloats[3]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_ScalePixels");
    return 0;
}
KOALA_INTEROP_3(Pixmap_ScalePixels, KBoolean, KNativePointer, KNativePointer, KFloat*)

KBoolean impl_Pixmap_Erase(KNativePointer pixmapPtr, KInt color) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_Erase");
    return 0;
}
KOALA_INTEROP_DIRECT_2(Pixmap_Erase, KBoolean, KNativePointer, KInt)

KBoolean impl_Pixmap_EraseSubset(KNativePointer pixmapPtr, KInt color, KInt rectInts[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Pixmap_EraseSubset");
    return 0;
}
KOALA_INTEROP_3(Pixmap_EraseSubset, KBoolean, KNativePointer, KInt, KInt*)
