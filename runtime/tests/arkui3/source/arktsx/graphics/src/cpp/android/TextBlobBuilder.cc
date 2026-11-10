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

#define LOG_TAG "GraphicsAndroidTextBlobBuilder"

KNativePointer impl_TextBlobBuilder_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobBuilder_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(TextBlobBuilder_GetFinalizer, KNativePointer)

KNativePointer impl_TextBlobBuilder_Make() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobBuilder_Make");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(TextBlobBuilder_Make, KNativePointer)

KNativePointer impl_TextBlobBuilder_Build(KNativePointer tbbPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobBuilder_Build");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(TextBlobBuilder_Build, KNativePointer, KNativePointer)

void impl_TextBlobBuilder_AppendRun(KNativePointer tbbPtr, KNativePointer fontPtr, KInteropBuffer glyphs, KFloat x, KFloat y, KFloat* rectFloats) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobBuilder_AppendRun");
}
KOALA_INTEROP_V6(TextBlobBuilder_AppendRun, KNativePointer, KNativePointer, KInteropBuffer, KFloat, KFloat, KFloat*)

void impl_TextBlobBuilder_AppendRunPosH(KNativePointer tbbPtr, KNativePointer fontPtr, KInteropBuffer glyphs, KInteropBuffer xs, KFloat y, KFloat* rectFloats) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobBuilder_AppendRunPosH");
}
KOALA_INTEROP_V6(TextBlobBuilder_AppendRunPosH, KNativePointer, KNativePointer, KInteropBuffer, KInteropBuffer, KFloat, KFloat*)

void impl_TextBlobBuilder_AppendRunPos(KNativePointer tbbPtr, KNativePointer fontPtr, KInteropBuffer glyphs, KInteropBuffer pos, KFloat* rectFloats) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobBuilder_AppendRunPos");
}
KOALA_INTEROP_V5(TextBlobBuilder_AppendRunPos, KNativePointer, KNativePointer, KInteropBuffer, KInteropBuffer, KFloat*)

void impl_TextBlobBuilder_AppendRunRSXform(KNativePointer tbbPtr, KNativePointer fontPtr, KInteropBuffer glyphs, KFloat* xformArr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: TextBlobBuilder_AppendRunRSXform");
}
KOALA_INTEROP_V4(TextBlobBuilder_AppendRunRSXform, KNativePointer, KNativePointer, KInteropBuffer, KFloat*)
