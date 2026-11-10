/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "libc-interop.h"
#include <clocale>
#include <cstdlib>
#include <cstring>
#include <string>

KInt impl_PlatformOS_CurrentOS() {
#if defined(KOALA_OHOS)
    return 1;
#elif defined(KOALA_ANDROID)
    return 3;
#elif defined(KOALA_LINUX)
    return 4;
#elif defined(KOALA_WINDOWS)
    return 5;
#elif defined(KOALA_MACOS)
    return 6;
#elif defined(KOALA_IOS)
    return 7;
#elif defined(KOALA_WASM)
    return 8;
#else
    return 0;
#endif
}
KOALA_INTEROP_DIRECT_0(PlatformOS_CurrentOS, KInt)

KStringPtr impl_PlatformOS_GetSystemLocale() {
    // setlocale(query) queries the current locale without changing it.
    // LC_MESSAGES is a POSIX extension absent on Windows (mingw).
    // TODO: on OHOS, call Global::I18n::LocaleConfig::GetSystemLocale() via libi18n.z
    // when the proper SDK headers/linking are available.
#ifdef LC_MESSAGES
    const char* locale = setlocale(LC_MESSAGES, nullptr);
#else
    const char* locale = setlocale(LC_ALL, nullptr);
#endif
    if (!locale || !*locale || strcmp(locale, "C") == 0 || strcmp(locale, "POSIX") == 0) {
        locale = getenv("LANG");
    }
    if (!locale || !*locale || strcmp(locale, "C") == 0 || strcmp(locale, "POSIX") == 0) {
        locale = getenv("LC_ALL");
    }
    if (!locale || !*locale || strcmp(locale, "C") == 0 || strcmp(locale, "POSIX") == 0) {
        locale = "en-US";
    }
    return KStringPtr(locale);
}
KOALA_INTEROP_0(PlatformOS_GetSystemLocale, KStringPtr)
