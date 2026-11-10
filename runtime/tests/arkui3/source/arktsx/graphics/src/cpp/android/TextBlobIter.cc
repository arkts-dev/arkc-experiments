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

#define LOG_TAG "GraphicsAndroidTextBlobIter"

KNativePointer impl_TextBlobIter_Create(KNativePointer textBlobPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobIter_Create");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_Create, KNativePointer, KNativePointer)

KNativePointer impl_TextBlobIter_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobIter_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(TextBlobIter_GetFinalizer, KNativePointer)

KBoolean impl_TextBlobIter_Fetch(KNativePointer iterPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobIter_Fetch");
    return 0;
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_Fetch, KBoolean, KNativePointer)

KBoolean impl_TextBlobIter_HasNext(KNativePointer iterPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobIter_HasNext");
    return 0;
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_HasNext, KBoolean, KNativePointer)

KNativePointer impl_TextBlobIter_GetTypeface(KNativePointer iterPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobIter_GetTypeface");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_GetTypeface, KNativePointer, KNativePointer)

KInt impl_TextBlobIter_GetGlyphCount(KNativePointer iterPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobIter_GetGlyphCount");
    return 0;
}
KOALA_INTEROP_DIRECT_1(TextBlobIter_GetGlyphCount, KInt, KNativePointer)

KInteropBuffer impl_TextBlobIter_GetGlyphs(KNativePointer iterPtr, KInt max) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobIter_GetGlyphs");
    return KInteropBuffer(0, nullptr);
}
KOALA_INTEROP_2(TextBlobIter_GetGlyphs, KInteropBuffer, KNativePointer, KInt)
