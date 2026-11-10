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

#define LOG_TAG "GraphicsAndroidNativeRenderer"

KBoolean impl_checkNativeGeneratorEvents(KNativePointer dataPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: checkNativeGeneratorEvents");
    return 0;
}
KOALA_INTEROP_1(checkNativeGeneratorEvents, KBoolean, KNativePointer)

KNativePointer impl_GraphicsNativeRenderer_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: GraphicsNativeRenderer_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(GraphicsNativeRenderer_GetFinalizer, KNativePointer)

KInt impl_GraphicsNativeRenderer_SendMessageToRenderer(KNativePointer dataPtr, KInt id, KInt data1, KInt data2, KInt data3, KInt data4, KInt data5, KInt data6) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: GraphicsNativeRenderer_SendMessageToRenderer id=%d", id);
    return 0;
}
KOALA_INTEROP_8(GraphicsNativeRenderer_SendMessageToRenderer, KInt, KNativePointer, KInt, KInt, KInt, KInt, KInt, KInt, KInt)

KNativePointer impl_SkoalaNativeModule_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: SkoalaNativeModule_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(SkoalaNativeModule_GetFinalizer, KNativePointer)

KInt impl_SkoalaNativeModule_SendMessage(KNativePointer dataPtr, KInt id, KInt data1, KInt data2, KInt data3, KInt data4, KInt data5, KInt data6) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: SkoalaNativeModule_SendMessage id=%d", id);
    return 0;
}
KOALA_INTEROP_8(SkoalaNativeModule_SendMessage, KInt, KNativePointer, KInt, KInt, KInt, KInt, KInt, KInt, KInt)
