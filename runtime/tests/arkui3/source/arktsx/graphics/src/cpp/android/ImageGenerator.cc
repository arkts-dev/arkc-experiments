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

#define LOG_TAG "GraphicsAndroidImageGenerator"

// NativeImageGenerator stubs (referenced from skia/Image.cc)

KNativePointer impl_NativeImageGenerator_GetFinalizer() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: NativeImageGenerator_GetFinalizer");
    return nullptr;
}
KOALA_INTEROP_DIRECT_0(NativeImageGenerator_GetFinalizer, KNativePointer)

KNativePointer impl_NativeImageGenerator_MakeFromImage(KNativePointer imagePtr) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: NativeImageGenerator_MakeFromImage");
    return nullptr;
}
KOALA_INTEROP_1(NativeImageGenerator_MakeFromImage, KNativePointer, KNativePointer)
