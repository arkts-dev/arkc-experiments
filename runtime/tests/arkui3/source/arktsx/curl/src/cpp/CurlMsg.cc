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

// Helper function to get CurlMsgWrapper from KNativePointer
static CurlMsgWrapper* getMsgWrapper(KNativePointer handle) {
    return reinterpret_cast<CurlMsgWrapper*>(handle);
}

// Create a new CurlMsg wrapper (used by CurlMulti.info_read)
KNativePointer impl_CurlMsg_Init() {
    CurlMsgWrapper* wrapper = new CurlMsgWrapper();
    return reinterpret_cast<KNativePointer>(wrapper);
}
KOALA_INTEROP_0(CurlMsg_Init, KNativePointer)

// Get message type
KInt impl_CurlMsg_Get_msg(KNativePointer handle) {
    CurlMsgWrapper* wrapper = getMsgWrapper(handle);
    if (!wrapper) return 0;
    return wrapper->msg;
}
KOALA_INTEROP_DIRECT_1(CurlMsg_Get_msg, KInt, KNativePointer)

// Get easy handle as pointer to CurlEasyHandle (not CURL*)
// We need to map CURL* to CurlEasyHandle* using curlToHandleMap
KNativePointer impl_CurlMsg_Get_easy_handle(KNativePointer handle) {
    CurlMsgWrapper* wrapper = getMsgWrapper(handle);
    if (!wrapper || !wrapper->easy_handle) return nullptr;

    std::lock_guard<std::mutex> lock(curlToHandleMapMutex);
    auto it = curlToHandleMap.find(wrapper->easy_handle);
    if (it != curlToHandleMap.end()) {
        return reinterpret_cast<KNativePointer>(it->second);
    }
    // Not found (should not happen)
    return nullptr;
}
KOALA_INTEROP_DIRECT_1(CurlMsg_Get_easy_handle, KNativePointer, KNativePointer)

// Get result (CURLcode)
KInt impl_CurlMsg_Get_result(KNativePointer handle) {
    CurlMsgWrapper* wrapper = getMsgWrapper(handle);
    if (!wrapper) return 0;
    return wrapper->result;
}
KOALA_INTEROP_DIRECT_1(CurlMsg_Get_result, KInt, KNativePointer)

// Finalizer for CurlMsgWrapper
KNativePointer impl_CurlMsg_GetFinalizer() {
    return fnPtr<CurlMsgWrapper>([](CurlMsgWrapper* wrapper) {
        delete wrapper;
    });
}
KOALA_INTEROP_DIRECT_0(CurlMsg_GetFinalizer, KNativePointer)