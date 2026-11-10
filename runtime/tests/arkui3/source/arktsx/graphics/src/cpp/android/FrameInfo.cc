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

#define LOG_TAG "GraphicsAndroidFrameInfo"

KNativePointer impl_FrameInfo_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FrameInfo_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(FrameInfo_GetFinalizer, KNativePointer)

KInt impl_FrameInfo_GetRequiredFrame(KNativePointer fiPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FrameInfo_GetRequiredFrame");
    return 0;
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetRequiredFrame, KInt, KNativePointer)

KInt impl_FrameInfo_GetDuration(KNativePointer fiPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FrameInfo_GetDuration");
    return 0;
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetDuration, KInt, KNativePointer)

KBoolean impl_FrameInfo_GetFullyReceived(KNativePointer fiPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FrameInfo_GetFullyReceived");
    return 0;
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetFullyReceived, KBoolean, KNativePointer)

KInt impl_FrameInfo_GetAlphaType(KNativePointer fiPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FrameInfo_GetAlphaType");
    return 0;
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetAlphaType, KInt, KNativePointer)

KBoolean impl_FrameInfo_GetHasAlphaWithinBounds(KNativePointer fiPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FrameInfo_GetHasAlphaWithinBounds");
    return 0;
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetHasAlphaWithinBounds, KBoolean, KNativePointer)

KInt impl_FrameInfo_GetDisposalMethod(KNativePointer fiPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FrameInfo_GetDisposalMethod");
    return 0;
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetDisposalMethod, KInt, KNativePointer)

KInt impl_FrameInfo_GetBlendMode(KNativePointer fiPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FrameInfo_GetBlendMode");
    return 0;
}
KOALA_INTEROP_DIRECT_1(FrameInfo_GetBlendMode, KInt, KNativePointer)

void impl_FrameInfo_GetFrameRect(KNativePointer fiPtr, KInt result[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FrameInfo_GetFrameRect");
    result[0] = 0; result[1] = 0; result[2] = 0; result[3] = 0;
}
KOALA_INTEROP_V2(FrameInfo_GetFrameRect, KNativePointer, KInt*)
