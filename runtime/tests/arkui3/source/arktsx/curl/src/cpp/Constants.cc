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

#include "curl-interop.h"
#include <cstdio>

// Debug static initializer
static int curl_debug_init = []() {
    fprintf(stderr, "[curl-native] Constants.cc static initializer running\n");
    return 0;
}();

// Common curl functions
KStringPtr impl_Curl_Version() {
    const char* version = curl_version();
    return stringToKStringPtr(version ? version : "");
}
KOALA_INTEROP_0(Curl_Version, KStringPtr)

KStringPtr impl_Curl_Strerror(KInt code) {
    const char* error = curl_easy_strerror(static_cast<CURLcode>(code));
    return stringToKStringPtr(error ? error : "");
}
KOALA_INTEROP_1(Curl_Strerror, KStringPtr, KInt)

KStringPtr impl_Curl_Mstrerror(KInt code) {
    const char* error = curl_multi_strerror(static_cast<CURLMcode>(code));
    return stringToKStringPtr(error ? error : "");
}
KOALA_INTEROP_1(Curl_Mstrerror, KStringPtr, KInt)

KStringPtr impl_Curl_Shstrerror(KInt code) {
    const char* error = curl_share_strerror(static_cast<CURLSHcode>(code));
    return stringToKStringPtr(error ? error : "");
}
KOALA_INTEROP_1(Curl_Shstrerror, KStringPtr, KInt)

KInt impl_Curl_Global_init(KInt flags) {
    return curl_global_init(flags);
}
KOALA_INTEROP_DIRECT_1(Curl_Global_init, KInt, KInt)

void impl_Curl_Global_cleanup() {
    curl_global_cleanup();
}
KOALA_INTEROP_DIRECT_V0(Curl_Global_cleanup)

KStringPtr impl_Curl_Escape(const KStringPtr& string, KInt length) {
    CURL* curl = curl_easy_init();
    if (!curl) {
        return KStringPtr();
    }

    std::string str = kStringPtrToString(string);
    char* escaped = curl_easy_escape(curl, str.c_str(), length);
    curl_easy_cleanup(curl);

    if (!escaped) {
        return KStringPtr();
    }

    KStringPtr result = stringToKStringPtr(escaped);
    curl_free(escaped);
    return result;
}
KOALA_INTEROP_2(Curl_Escape, KStringPtr, KStringPtr, KInt)

KStringPtr impl_Curl_Unescape(const KStringPtr& string, KInt length, KNativePointer outlength) {
    CURL* curl = curl_easy_init();
    if (!curl) {
        return KStringPtr();
    }

    std::string str = kStringPtrToString(string);
    char* unescaped = curl_easy_unescape(curl, str.c_str(), length, reinterpret_cast<int*>(outlength));
    curl_easy_cleanup(curl);

    if (!unescaped) {
        return KStringPtr();
    }

    KStringPtr result = stringToKStringPtr(unescaped);
    curl_free(unescaped);
    return result;
}
KOALA_INTEROP_3(Curl_Unescape, KStringPtr, KStringPtr, KInt, KNativePointer)