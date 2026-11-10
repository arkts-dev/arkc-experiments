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

#include "common-interop.h"

KInt impl_PlatformOS_CurrentOS() {
#if defined(KOALA_OHOS)
    return 1;
#elif defined(KOALA_ANDROID)
    return 3;
#elif defined(KOALA_LINUX)
    return 4;
#elif defined(KOALA_WINDOWS)
    return 5;
#elif defined(KOALA_IOS)
    return 7;
#elif defined(KOALA_MACOS)
    return 6;
#elif defined(KOALA_WASM)
    return 8;
#else
    return 0;
#endif
}
KOALA_INTEROP_DIRECT_0(PlatformOS_CurrentOS, KInt)

KInt impl_Platform_currentCPU() {
#ifdef KOALA_WASM
    return 1;
#endif
#if defined(__x86_64__) || defined(_M_X64)
    return 2;
#endif
#if defined(__arm64__) || defined(__aarch64__)
    return 3;
#endif
#if defined(__arm__)
    return 4;
#endif
    return 0;
}
KOALA_INTEROP_0(Platform_currentCPU, KInt)

// No-op stub for non-Android platforms. The Android backend provides its own
// implementation in android/engine.cc which takes precedence.
#if !defined(KOALA_ANDROID)
void impl_Graphics_A11ySendEvent(KInt eventType) {
    (void)eventType;  // A11y event dispatch is only meaningful on Android
}
KOALA_INTEROP_DIRECT_V1(Graphics_A11ySendEvent, KInt)
#endif
