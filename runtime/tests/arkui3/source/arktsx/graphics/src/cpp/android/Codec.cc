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

#define LOG_TAG "GraphicsAndroidCodec"

KNativePointer impl_Codec_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(Codec_GetFinalizer, KNativePointer)

KNativePointer impl_Codec_MakeFromData(KNativePointer dataPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_MakeFromData");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(Codec_MakeFromData, KNativePointer, KNativePointer)

void impl_Codec_GetImageInfo(KNativePointer codecPtr, KInt imageInfoResult[6]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_GetImageInfo");
    for (int i = 0; i < 6; i++) imageInfoResult[i] = 0;
}
KOALA_INTEROP_V2(Codec_GetImageInfo, KNativePointer, KInt*)

void impl_Codec_GetSize(KNativePointer codecPtr, KInt packed[2]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_GetSize");
    packed[0] = 0;
    packed[1] = 0;
}
KOALA_INTEROP_V2(Codec_GetSize, KNativePointer, KInt*)

KInt impl_Codec_GetEncodedOrigin(KNativePointer codecPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_GetEncodedOrigin");
    return 0;
}
KOALA_INTEROP_DIRECT_1(Codec_GetEncodedOrigin, KInt, KNativePointer)

KInt impl_Codec_GetEncodedImageFormat(KNativePointer codecPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_GetEncodedImageFormat");
    return 0;
}
KOALA_INTEROP_DIRECT_1(Codec_GetEncodedImageFormat, KInt, KNativePointer)

void impl_Codec_ReadPixels(KNativePointer codecPtr, KNativePointer bitmapPtr, KInt frame, KInt priorFrame) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_ReadPixels");
}
KOALA_INTEROP_DIRECT_V4(Codec_ReadPixels, KNativePointer, KNativePointer, KInt, KInt)

KInt impl_Codec_GetFrameCount(KNativePointer codecPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_GetFrameCount");
    return 0;
}
KOALA_INTEROP_DIRECT_1(Codec_GetFrameCount, KInt, KNativePointer)

KNativePointer impl_Codec_GetFrameInfo(KNativePointer codecPtr, KInt frame) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_GetFrameInfo");
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(Codec_GetFrameInfo, KNativePointer, KNativePointer, KInt)

KNativePointer impl_Codec_GetFramesInfo(KNativePointer codecPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_GetFramesInfo");
    return nullptr;
}
KOALA_INTEROP_1(Codec_GetFramesInfo, KNativePointer, KNativePointer)

void impl_Codec_FramesInfo_Delete(KNativePointer framesPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_FramesInfo_Delete");
}
KOALA_INTEROP_V1(Codec_FramesInfo_Delete, KNativePointer)

KInt impl_Codec_FramesInfo_GetSize(KNativePointer framesPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_FramesInfo_GetSize");
    return 0;
}
KOALA_INTEROP_1(Codec_FramesInfo_GetSize, KInt, KNativePointer)

KNativePointer impl_Codec_FramesInfo_GetInfo(KNativePointer framesPtr, KInt index) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_FramesInfo_GetInfo");
    return nullptr;
}
KOALA_INTEROP_2(Codec_FramesInfo_GetInfo, KNativePointer, KNativePointer, KInt)

KInt impl_Codec_GetRepetitionCount(KNativePointer codecPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Codec_GetRepetitionCount");
    return 0;
}
KOALA_INTEROP_DIRECT_1(Codec_GetRepetitionCount, KInt, KNativePointer)
