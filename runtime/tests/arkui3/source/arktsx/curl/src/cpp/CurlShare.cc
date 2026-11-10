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

// Helper function to get CurlShareHandle from pointer
static CurlShareHandle* getShareHandle(KNativePointer handle) {
    return reinterpret_cast<CurlShareHandle*>(handle);
}

// Share interface implementation
KNativePointer impl_CurlShare_init() {
    CurlShareHandle* handle = new CurlShareHandle();
    handle->share = curl_share_init();
    return reinterpret_cast<KNativePointer>(handle);
}
KOALA_INTEROP_DIRECT_0(CurlShare_init, KNativePointer)

KInt impl_CurlShare_cleanup(KNativePointer handle) {
    CurlShareHandle* share = getShareHandle(handle);
    if (!share) {
        return CURLSHE_BAD_OPTION;
    }

    CURLSHcode result = curl_share_cleanup(share->share);
    if (result == CURLSHE_OK) {
        delete share;
    }
    return result;
}
KOALA_INTEROP_DIRECT_1(CurlShare_cleanup, KInt, KNativePointer)

// Memory management finalizer for Share
KNativePointer impl_CurlShare_GetFinalizer() {
    return fnPtr<CurlShareHandle>([](CurlShareHandle* handle) {
        if (handle->share) {
            curl_share_cleanup(handle->share);
        }
        delete handle;
    });
}
KOALA_INTEROP_DIRECT_0(CurlShare_GetFinalizer, KNativePointer)