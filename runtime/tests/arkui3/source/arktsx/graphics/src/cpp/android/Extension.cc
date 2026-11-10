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

#define LOG_TAG "GraphicsAndroidExtension"

KBoolean impl_Extension_ColorType_IsAlwaysOpaque(KInt value) {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Extension_ColorType_IsAlwaysOpaque");
    return 0;
}
KOALA_INTEROP_DIRECT_1(Extension_ColorType_IsAlwaysOpaque, KBoolean, KInt)

KInt impl_Extension_ColorType_GetN32() {
    __android_log_print(ANDROID_LOG_WARN, LOG_TAG, "NOT IMPLEMENTED: Extension_ColorType_GetN32");
    return 0;
}
KOALA_INTEROP_DIRECT_0(Extension_ColorType_GetN32, KInt)
