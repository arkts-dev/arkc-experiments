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

#define LOG_TAG "GraphicsAndroidFontStyleSet"

KNativePointer impl_FontStyleSet_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FontStyleSet_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(FontStyleSet_GetFinalizer, KNativePointer)

KNativePointer impl_FontStyleSet_MakeEmpty() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FontStyleSet_MakeEmpty");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(FontStyleSet_MakeEmpty, KNativePointer)

KInt impl_FontStyleSet_GetCount(KNativePointer fssPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FontStyleSet_GetCount");
    return 0;
}
KOALA_INTEROP_DIRECT_1(FontStyleSet_GetCount, KInt, KNativePointer)

void impl_FontStyleSet_GetStyle(KNativePointer fssPtr, KInt index, KInt outFontStyle[3]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FontStyleSet_GetStyle");
    outFontStyle[0] = 0;
    outFontStyle[1] = 0;
    outFontStyle[2] = 0;
}
KOALA_INTEROP_V3(FontStyleSet_GetStyle, KNativePointer, KInt, KInt*)

KStringPtr impl_FontStyleSet_GetStyleName(KNativePointer fssPtr, KInt index) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FontStyleSet_GetStyleName");
    return KStringPtr();
}
KOALA_INTEROP_2(FontStyleSet_GetStyleName, KStringPtr, KNativePointer, KInt)

KNativePointer impl_FontStyleSet_GetTypeface(KNativePointer fssPtr, KInt index) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FontStyleSet_GetTypeface");
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(FontStyleSet_GetTypeface, KNativePointer, KNativePointer, KInt)

KNativePointer impl_FontStyleSet_MatchStyle(KNativePointer fssPtr, KInt fontStyle[3]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: FontStyleSet_MatchStyle");
    return nullptr;
}
KOALA_INTEROP_2(FontStyleSet_MatchStyle, KNativePointer, KNativePointer, KInt*)
