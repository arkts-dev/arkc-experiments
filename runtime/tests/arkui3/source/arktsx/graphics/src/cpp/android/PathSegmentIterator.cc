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

#define LOG_TAG "GraphicsAndroidPathSegmentIterator"

KNativePointer impl_PathSegmentIterator_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathSegmentIterator_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(PathSegmentIterator_GetFinalizer, KNativePointer)

KNativePointer impl_PathSegmentIterator_Make(KNativePointer pathPtr, KBoolean forceClose) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathSegmentIterator_Make");
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(PathSegmentIterator_Make, KNativePointer, KNativePointer, KBoolean)

void impl_PathSegmentIterator_Next(KNativePointer iterPtr, KFloat pathSegmentData[11]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathSegmentIterator_Next");
    for (int i = 0; i < 11; i++) pathSegmentData[i] = 0.0f;
}
KOALA_INTEROP_V2(PathSegmentIterator_Next, KNativePointer, KFloat*)

KBoolean impl_PathSegmentIterator_IsClosedContour(KNativePointer iterPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathSegmentIterator_IsClosedContour");
    return 0;
}
KOALA_INTEROP_DIRECT_1(PathSegmentIterator_IsClosedContour, KBoolean, KNativePointer)
