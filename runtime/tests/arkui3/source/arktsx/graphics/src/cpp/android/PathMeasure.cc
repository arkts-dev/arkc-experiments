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

#define LOG_TAG "GraphicsAndroidPathMeasure"

KNativePointer impl_PathMeasure_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathMeasure_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(PathMeasure_GetFinalizer, KNativePointer)

KNativePointer impl_PathMeasure_Make() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathMeasure_Make");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(PathMeasure_Make, KNativePointer)

KNativePointer impl_PathMeasure_MakePath(KNativePointer pathPtr, KBoolean forceClosed, KFloat resScale) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathMeasure_MakePath");
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(PathMeasure_MakePath, KNativePointer, KNativePointer, KBoolean, KFloat)

void impl_PathMeasure_SetPath(KNativePointer pmPtr, KNativePointer pathPtr, KBoolean forceClosed) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathMeasure_SetPath");
}
KOALA_INTEROP_DIRECT_V3(PathMeasure_SetPath, KNativePointer, KNativePointer, KBoolean)

KFloat impl_PathMeasure_GetLength(KNativePointer pmPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathMeasure_GetLength");
    return 0.0f;
}
KOALA_INTEROP_DIRECT_1(PathMeasure_GetLength, KFloat, KNativePointer)

KBoolean impl_PathMeasure_GetPosition(KNativePointer pmPtr, KFloat distance, KFloat data[2]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathMeasure_GetPosition");
    data[0] = 0.0f; data[1] = 0.0f;
    return 0;
}
KOALA_INTEROP_3(PathMeasure_GetPosition, KBoolean, KNativePointer, KFloat, KFloat*)

KBoolean impl_PathMeasure_GetTangent(KNativePointer pmPtr, KFloat distance, KFloat data[2]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathMeasure_GetTangent");
    data[0] = 0.0f; data[1] = 0.0f;
    return 0;
}
KOALA_INTEROP_3(PathMeasure_GetTangent, KBoolean, KNativePointer, KFloat, KFloat*)

KBoolean impl_PathMeasure_GetRSXform(KNativePointer pmPtr, KFloat distance, KFloat data[4]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathMeasure_GetRSXform");
    data[0] = 0.0f; data[1] = 0.0f; data[2] = 0.0f; data[3] = 0.0f;
    return 0;
}
KOALA_INTEROP_3(PathMeasure_GetRSXform, KBoolean, KNativePointer, KFloat, KFloat*)

KBoolean impl_PathMeasure_GetMatrix(KNativePointer pmPtr, KFloat distance, KBoolean getPosition, KBoolean getTangent, KFloat data[9]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathMeasure_GetMatrix");
    for (int i = 0; i < 9; i++) data[i] = 0.0f;
    return 0;
}
KOALA_INTEROP_5(PathMeasure_GetMatrix, KBoolean, KNativePointer, KFloat, KBoolean, KBoolean, KFloat*)

KNativePointer impl_PathMeasure_GetSegment(KNativePointer pmPtr, KFloat startD, KFloat endD, KBoolean startWithMoveTo) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathMeasure_GetSegment");
    return nullptr;
}
KOALA_INTEROP_DIRECT_4(PathMeasure_GetSegment, KNativePointer, KNativePointer, KFloat, KFloat, KBoolean)

KBoolean impl_PathMeasure_GetClosed(KNativePointer pmPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathMeasure_GetClosed");
    return 0;
}
KOALA_INTEROP_DIRECT_1(PathMeasure_GetClosed, KBoolean, KNativePointer)

KBoolean impl_PathMeasure_NextContour(KNativePointer pmPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathMeasure_NextContour");
    return 0;
}
KOALA_INTEROP_DIRECT_1(PathMeasure_NextContour, KBoolean, KNativePointer)
