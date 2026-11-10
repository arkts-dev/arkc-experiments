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

#define LOG_TAG "GraphicsAndroidPathEffect"

KNativePointer impl_PathEffect_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathEffect_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(PathEffect_GetFinalizer, KNativePointer)

KNativePointer impl_PathEffect_MakeSum(KNativePointer firstPtr, KNativePointer secondPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathEffect_MakeSum");
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(PathEffect_MakeSum, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_PathEffect_MakeCompose(KNativePointer outerPtr, KNativePointer innerPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathEffect_MakeCompose");
    return nullptr;
}
KOALA_INTEROP_DIRECT_2(PathEffect_MakeCompose, KNativePointer, KNativePointer, KNativePointer)

KNativePointer impl_PathEffect_MakePath1D(KNativePointer pathPtr, KFloat advance, KFloat phase, KInt style) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathEffect_MakePath1D");
    return nullptr;
}
KOALA_INTEROP_DIRECT_4(PathEffect_MakePath1D, KNativePointer, KNativePointer, KFloat, KFloat, KInt)

KNativePointer impl_PathEffect_MakePath2D(KFloat matrixArr[9], KNativePointer pathPtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathEffect_MakePath2D");
    return nullptr;
}
KOALA_INTEROP_2(PathEffect_MakePath2D, KNativePointer, KFloat*, KNativePointer)

KNativePointer impl_PathEffect_MakeLine2D(KFloat width, KFloat matrixArr[9]) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathEffect_MakeLine2D");
    return nullptr;
}
KOALA_INTEROP_2(PathEffect_MakeLine2D, KNativePointer, KFloat, KFloat*)

KNativePointer impl_PathEffect_MakeCorner(KFloat radius) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathEffect_MakeCorner");
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(PathEffect_MakeCorner, KNativePointer, KFloat)

KNativePointer impl_PathEffect_MakeDash(KFloat* intervalsArray, KInt count, KFloat phase) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathEffect_MakeDash");
    return nullptr;
}
KOALA_INTEROP_3(PathEffect_MakeDash, KNativePointer, KFloat*, KInt, KFloat)
KNativePointer impl_PathEffect_MakeDiscrete(KFloat segLength, KFloat dev, KUInt seed) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: PathEffect_MakeDiscrete");
    return nullptr;
}
KOALA_INTEROP_DIRECT_3(PathEffect_MakeDiscrete, KNativePointer, KFloat, KFloat, KUInt)
