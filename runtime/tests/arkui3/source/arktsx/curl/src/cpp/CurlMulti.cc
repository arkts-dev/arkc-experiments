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

// Helper function to get CurlMultiHandle from KNativePointer
static CurlMultiHandle* getMultiHandle(KNativePointer handle) {
    return reinterpret_cast<CurlMultiHandle*>(handle);
}

// Multi interface implementation
KNativePointer impl_CurlMulti_Init() {
    CurlMultiHandle* handle = new CurlMultiHandle();
    handle->multi = curl_multi_init();
    return reinterpret_cast<KNativePointer>(handle);
}
KOALA_INTEROP_DIRECT_0(CurlMulti_Init, KNativePointer)

KInt impl_CurlMulti_Cleanup(KNativePointer handle) {
    CurlMultiHandle* multi = getMultiHandle(handle);
    if (!multi) {
        return CURLM_BAD_HANDLE;
    }

    CURLMcode result = curl_multi_cleanup(multi->multi);
    if (result == CURLM_OK) {
        delete multi;
    }
    return result;
}
KOALA_INTEROP_DIRECT_1(CurlMulti_Cleanup, KInt, KNativePointer)

KInt impl_CurlMulti_Add_handle(KNativePointer multi_handle, KNativePointer easy_handle) {
    CurlMultiHandle* multi = getMultiHandle(multi_handle);
    CurlEasyHandle* easy = reinterpret_cast<CurlEasyHandle*>(easy_handle);

    if (!multi || !multi->multi || !easy || !easy->curl) {
        return CURLM_BAD_HANDLE;
    }

    return curl_multi_add_handle(multi->multi, easy->curl);
}
KOALA_INTEROP_DIRECT_2(CurlMulti_Add_handle, KInt, KNativePointer, KNativePointer)

KInt impl_CurlMulti_Remove_handle(KNativePointer multi_handle, KNativePointer easy_handle) {
    CurlMultiHandle* multi = getMultiHandle(multi_handle);
    CurlEasyHandle* easy = reinterpret_cast<CurlEasyHandle*>(easy_handle);

    if (!multi || !multi->multi || !easy || !easy->curl) {
        return CURLM_BAD_HANDLE;
    }

    return curl_multi_remove_handle(multi->multi, easy->curl);
}
KOALA_INTEROP_DIRECT_2(CurlMulti_Remove_handle, KInt, KNativePointer, KNativePointer)

KInt impl_CurlMulti_Perform(KVMContext vmContext, KNativePointer handle, KInt* running_handles) {
    // Save previous VM context and set current for callbacks invoked during perform
    KVMContext prevContext = s_currentVMContext;
    s_currentVMContext = vmContext;

    CurlMultiHandle* multi = getMultiHandle(handle);
    if (!multi || !multi->multi) {
        s_currentVMContext = prevContext;  // Restore before returning
        return CURLM_BAD_HANDLE;
    }

    int running = 0;
    // Here write callbacks arre called.
    CURLMcode result = curl_multi_perform(multi->multi, &running);

    // Restore previous VM context
    s_currentVMContext = prevContext;

    if (running_handles) {
        running_handles[0] = running;
    }

    return result;
}
KOALA_INTEROP_CTX_2(CurlMulti_Perform, KInt, KNativePointer, KInt*)

// Memory management finalizer for Multi
KNativePointer impl_CurlMulti_GetFinalizer() {
    return fnPtr<CurlMultiHandle>([](CurlMultiHandle* handle) {
        if (handle->multi) {
            curl_multi_cleanup(handle->multi);
        }
        delete handle;
    });
}
KOALA_INTEROP_DIRECT_0(CurlMulti_GetFinalizer, KNativePointer)


KNativePointer impl_CurlMulti_Info_read(KNativePointer handle, KInt* msgs_in_queue) {
    CurlMultiHandle* multi = getMultiHandle(handle);
    if (!multi || !multi->multi) {
        if (msgs_in_queue) {
            msgs_in_queue[0] = 0;
        }
        return nullptr;
    }

    int count = 0;
    CURLMsg* msg = curl_multi_info_read(multi->multi, &count);
    if (msgs_in_queue) {
        msgs_in_queue[0] = count;
    }

    if (!msg) {
        return nullptr;
    }

    // Create wrapper with copied fields
    CurlMsgWrapper* wrapper = new CurlMsgWrapper(msg->msg, msg->easy_handle, msg->data.result);
    return reinterpret_cast<KNativePointer>(wrapper);
}
KOALA_INTEROP_2(CurlMulti_Info_read, KNativePointer, KNativePointer, KInt*)

// Stub implementations for missing multi functions
KInt impl_CurlMulti_Wait(KNativePointer handle, KNativePointer extra_fds, KInt extra_nfds, KInt timeout_ms, KInt* ret) {
    CurlMultiHandle* multi = getMultiHandle(handle);
    if (!multi || !multi->multi) return CURLM_BAD_HANDLE;

    int numfds = 0;
    CURLMcode result = curl_multi_wait(multi->multi,
                                        extra_nfds == 0 ? nullptr : reinterpret_cast<struct curl_waitfd*>(extra_fds),
                                        static_cast<unsigned int>(extra_nfds),
                                        timeout_ms,
                                        &numfds);
    if (ret) {
        ret[0] = numfds;
    }
    return result;
}
KOALA_INTEROP_5(CurlMulti_Wait, KInt, KNativePointer, KNativePointer, KInt, KInt, KInt*)

KInt impl_CurlMulti_Poll(KNativePointer handle, KNativePointer extra_fds, KInt extra_nfds, KInt timeout_ms, KInt* ret) {
    CurlMultiHandle* multi = getMultiHandle(handle);
    if (!multi || !multi->multi) return CURLM_BAD_HANDLE;

    int numfds = 0;
    CURLMcode result = curl_multi_poll(multi->multi,
                                        extra_nfds == 0 ? nullptr : reinterpret_cast<struct curl_waitfd*>(extra_fds),
                                        static_cast<unsigned int>(extra_nfds),
                                        timeout_ms,
                                        &numfds);
    if (ret) {
        ret[0] = numfds;
    }
    return result;
}
KOALA_INTEROP_5(CurlMulti_Poll, KInt, KNativePointer, KNativePointer, KInt, KInt, KInt*)

KInt impl_CurlMulti_Wakeup(KNativePointer handle) {
    CurlMultiHandle* multi = getMultiHandle(handle);
    if (!multi || !multi->multi) return CURLM_BAD_HANDLE;

    return curl_multi_wakeup(multi->multi);
}
KOALA_INTEROP_DIRECT_1(CurlMulti_Wakeup, KInt, KNativePointer)

KInt impl_CurlMulti_Socket_action(KNativePointer handle, KInt sockfd, KInt ev_bitmask, KInt* running_handles) {
    CurlMultiHandle* multi = getMultiHandle(handle);
    if (!multi || !multi->multi) return CURLM_BAD_HANDLE;

    int running = 0;
    CURLMcode result = curl_multi_socket_action(multi->multi, sockfd, ev_bitmask, &running);
    if (running_handles) {
        running_handles[0] = running;
    }
    return result;
}
KOALA_INTEROP_4(CurlMulti_Socket_action, KInt, KNativePointer, KInt, KInt, KInt*)

KInt impl_CurlMulti_Assign(KNativePointer handle, KInt sockfd, KNativePointer sockptr) {
    CurlMultiHandle* multi = getMultiHandle(handle);
    if (!multi || !multi->multi) return CURLM_BAD_HANDLE;
    return curl_multi_assign(multi->multi, sockfd, sockptr);
}
KOALA_INTEROP_DIRECT_3(CurlMulti_Assign, KInt, KNativePointer, KInt, KNativePointer)

KInt impl_CurlMulti_Setopt_int64(KNativePointer handle, KInt option, KLong value) {
    CurlMultiHandle* multi = getMultiHandle(handle);
    if (!multi || !multi->multi) return CURLM_BAD_HANDLE;
    // TODO: implement
    return CURLM_OK;
}
KOALA_INTEROP_DIRECT_3(CurlMulti_Setopt_int64, KInt, KNativePointer, KInt, KLong)

KInt impl_CurlMulti_Setopt(KNativePointer handle, KInt option, KNativePointer value) {
    CurlMultiHandle* multi = getMultiHandle(handle);
    if (!multi || !multi->multi) return CURLM_BAD_HANDLE;
    // TODO: implement
    return CURLM_OK;
}
KOALA_INTEROP_DIRECT_3(CurlMulti_Setopt, KInt, KNativePointer, KInt, KNativePointer)
