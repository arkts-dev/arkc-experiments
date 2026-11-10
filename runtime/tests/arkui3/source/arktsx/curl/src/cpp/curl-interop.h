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

#ifndef CURL_INTEROP_H
#define CURL_INTEROP_H

#ifdef KOALA_WINDOWS
#include <windows.h>
#undef interface
#endif

#include <curl/curl.h>
#include <string>
#include <functional>
#include <memory>
#include <mutex>

#include "koala-types.h"
#include "common-interop.h"
#include "interop-logging.h"
#include "callback-resource.h"
#include <map>

// Thread-local VM context for callbacks
extern thread_local KVMContext s_currentVMContext;

// Callback kind constants for curl module
enum CurlCallbackKind {
    KIND_CURL_WRITE = 1000,
    KIND_CURL_READ = 1001,
    KIND_CURL_PROGRESS = 1002,
    KIND_CURL_HEADER = 1003,
    KIND_CURL_DEBUG = 1004
};

// API kind for curl module (different from graphics module's 10)
static const int CURL_API_KIND = 11;

// Type conversions
inline KStringPtr stringToKStringPtr(const std::string& str) {
    return KStringPtr(str.c_str(), str.length(), true);
}

inline std::string kStringPtrToString(const KStringPtr& str) {
    if (str.isNull()) return std::string();
    return std::string(str.c_str(), str.length());
}

// Forward declaration for map
struct CurlEasyHandle;
// Map CURL* to CurlEasyHandle* for looking up easy handles from CURLMsg
extern std::map<CURL*, CurlEasyHandle*> curlToHandleMap;
extern std::mutex curlToHandleMapMutex;

struct CurlEasyHandle {
    CURL* curl;
    KInt writeCallbackId;
    KInt readCallbackId;
    KInt progressCallbackId;
    KInt headerCallbackId;
    KInt debugCallbackId;
    std::string receivedData;
    // Store POST data to keep it alive until curl_easy_perform is called
    // libcurl doesn't copy CURLOPT_POSTFIELDS string, just keeps a pointer
    std::string postData;
    // Store HTTP headers slist to free it on cleanup
    curl_slist* headers;
    KVMContext vmContext;

    CurlEasyHandle() : curl(nullptr), writeCallbackId(0), readCallbackId(0), progressCallbackId(0), headerCallbackId(0), debugCallbackId(0), headers(nullptr), vmContext(nullptr) {}

    ~CurlEasyHandle() {
        // Free headers slist if it exists
        if (headers) {
            if (curl) curl_easy_setopt(curl, CURLOPT_HTTPHEADER, nullptr);
            curl_slist_free_all(headers);
            headers = nullptr;
        }
        if (curl) {
            {
                // The erase must hold the same mutex as every other map access
                // (impl_CurlEasy_Init inserts under it). The GC finalizer runs
                // on a worker thread and can erase concurrently with an insert
                // on the test/caller thread, corrupting the std::map red-black
                // tree and crashing the next insert.
                std::lock_guard<std::mutex> lock(curlToHandleMapMutex);
                curlToHandleMap.erase(curl);
            }
            curl_easy_cleanup(curl);
            curl = nullptr;
        }
    }
};

struct CurlMultiHandle {
    CURLM* multi;

    CurlMultiHandle() : multi(nullptr) {}

    ~CurlMultiHandle() {
        if (multi) {
            curl_multi_cleanup(multi);
        }
    }
};

struct CurlShareHandle {
    CURLSH* share;

    CurlShareHandle() : share(nullptr) {}

    ~CurlShareHandle() {
        if (share) {
            curl_share_cleanup(share);
        }
    }
};

// Wrapper for CURLMsg to expose fields to ArkTS
struct CurlMsgWrapper {
    int msg;
    CURL* easy_handle;
    int result;

    CurlMsgWrapper() : msg(0), easy_handle(nullptr), result(0) {}
    CurlMsgWrapper(int m, CURL* easy, int r) : msg(m), easy_handle(easy), result(r) {}
};

// C callback that calls ArkTS callback
extern "C" size_t write_callback(char* buffer, size_t size, size_t nitems, void* userdata);
extern "C" size_t read_callback(char* buffer, size_t size, size_t nitems, void* userdata);
extern "C" int progress_callback(void* clientp, double dltotal, double dlnow, double ultotal, double ulnow);
extern "C" size_t header_callback(char* buffer, size_t size, size_t nitems, void* userdata);
extern "C" int debug_callback(CURL* handle, curl_infotype type, char* data, size_t size, void* userdata);

// Helper to call ArkTS write callback
size_t callArktsWriteCallback(KVMContext vmContext, KNativePointer callbackHandle, char* buffer, size_t size, size_t nitems);

// Helper functions for converting string arrays to curl_slist
std::vector<std::string> stringListToVector(KStringList strList);
curl_slist* buildCurlSlist(const std::vector<std::string>& strings);

// C++ API functions exposed to ArkTS
// Actual extern "C" entry points are generated by KOALA_INTEROP_* macros in .cc files
    // Easy interface
    KNativePointer impl_CurlEasy_Init();
    void impl_CurlEasy_Cleanup(KNativePointer handle);
    void impl_CurlEasy_Reset(KNativePointer handle);
    KNativePointer impl_CurlEasy_Duphandle(KNativePointer handle);

    KInt impl_CurlEasy_Setopt_int(KNativePointer handle, KInt option, KLong value);
    KInt impl_CurlEasy_Setopt_string(KNativePointer handle, KInt option, const KStringPtr& value);
    KInt impl_CurlEasy_Setopt_pointer(KNativePointer handle, KInt option, KNativePointer value);
    KInt impl_CurlEasy_Setopt_callback(KNativePointer handle, KInt option, KInt value);
    KInt impl_CurlEasy_Setopt_writecallback(KNativePointer handle, KInt option, KInt callbackId);
    KInt impl_CurlEasy_Setopt_readcallback(KNativePointer handle, KInt option, KInt callbackId);
    KInt impl_CurlEasy_Setopt_progresscallback(KNativePointer handle, KInt option, KInt callbackId);
    KInt impl_CurlEasy_Setopt_headercallback(KNativePointer handle, KInt option, KInt callbackId);
    KInt impl_CurlEasy_Setopt_debugcallback(KNativePointer handle, KInt option, KInt callbackId);

    KInt impl_CurlEasy_Perform(KNativePointer handle);
    KInt impl_CurlEasy_Send(KNativePointer handle, KByte* data, KInt size, KNativePointer n);
    KInt impl_CurlEasy_Recv(KNativePointer handle, KByte* data, KInt size, KNativePointer n);
    KInt impl_CurlEasy_Pause(KNativePointer handle, KInt bitmask);

    KInt impl_CurlEasy_Getinfo_int(KNativePointer handle, KInt info, KNativePointer value);
    KStringPtr impl_CurlEasy_Getinfo_string(KNativePointer handle, KInt info);
    KInt impl_CurlEasy_Getinfo_long(KNativePointer handle, KInt info, KLong value);
    KInt impl_CurlEasy_Getinfo_double(KNativePointer handle, KInt info, KDouble value);
    KStringPtr impl_CurlEasy_Escape(const KStringPtr& string, KInt length);
    KStringPtr impl_CurlEasy_Unescape(const KStringPtr& string, KInt length, KNativePointer outlength);
    KStringPtr impl_CurlEasy_Get_received_data(KNativePointer handle);

    // WebSocket operations
    KInt impl_CurlEasy_WsSend(KNativePointer handle, KNativePointer data, KInt size, KLong fragsize, KInt flags);
    KInt impl_CurlEasy_WsRecv(KNativePointer handle, KNativePointer data, KInt size, KNativePointer metaOut);
    KInt impl_CurlEasy_WsMeta(KNativePointer handle, KNativePointer metaOut);

    // New easy interface functions
    void impl_CurlEasy_Set_write_function_data(KVMContext vmContext, KNativePointer handle, KInt callbackId);
    void impl_CurlEasy_MemoryCopy(KNativePointer destination, KInt destinationLength, KNativePointer source, KInt sourceLength);

    // CurlMsg interface
    KNativePointer impl_CurlMsg_init();
    KInt impl_CurlMsg_get_msg(KNativePointer handle);
    KNativePointer impl_CurlMsg_get_easy_handle(KNativePointer handle);
    KInt impl_CurlMsg_get_result(KNativePointer handle);
    KNativePointer impl_CurlMsg_GetFinalizer();

    // Memory management finalizers
    KNativePointer impl_CurlEasy_GetFinalizer();
    KNativePointer impl_CurlMulti_GetFinalizer();
    KNativePointer impl_CurlShare_GetFinalizer();
    KNativePointer impl_CurlSList_GetFinalizer();

    // CurlSList interface for HTTP headers
    KNativePointer impl_CurlSList_Create();
    KInt impl_CurlSList_Append(KNativePointer handle, const KStringPtr& value);
    KNativePointer impl_CurlSList_Native_pointer(KNativePointer handle);
    void impl_CurlSList_Cleanup(KNativePointer handle);

    // Multi interface (basic for now)
    KNativePointer impl_CurlMulti_init();
    KInt impl_CurlMulti_cleanup(KNativePointer handle);
    KInt impl_CurlMulti_add_handle(KNativePointer multi_handle, KNativePointer easy_handle);
    KInt impl_CurlMulti_remove_handle(KNativePointer multi_handle, KNativePointer easy_handle);
    KInt impl_CurlMulti_perform(KNativePointer handle, KNativePointer running_handles);
    KInt impl_CurlMulti_wait(KNativePointer handle, KNativePointer extra_fds, KInt extra_nfds, KInt timeout_ms, KNativePointer ret);
    KInt impl_CurlMulti_poll(KNativePointer handle, KNativePointer extra_fds, KInt extra_nfds, KInt timeout_ms, KNativePointer ret);
    KInt impl_CurlMulti_wakeup(KNativePointer handle);
    KInt impl_CurlMulti_socket_action(KNativePointer handle, KInt sockfd, KInt ev_bitmask, KNativePointer running_handles);
    KInt impl_CurlMulti_assign(KNativePointer handle, KInt sockfd, KNativePointer sockptr);
    KNativePointer impl_CurlMulti_info_read(KNativePointer handle, KNativePointer msgs_in_queue);
    KInt impl_CurlMulti_setopt_int64(KNativePointer handle, KInt option, KLong value);
    KInt impl_CurlMulti_setopt(KNativePointer handle, KInt option, KNativePointer value);

    // Share interface (basic for now)
    KNativePointer impl_CurlShare_init();
    KInt impl_CurlShare_cleanup(KNativePointer handle);

    // Common curl functions
    KStringPtr impl_Curl_Version();
    KStringPtr impl_Curl_Strerror(KInt code);
    KInt impl_Curl_Global_init(KInt flags);
    void impl_Curl_Global_cleanup();
    KStringPtr impl_Curl_Escape(const KStringPtr& string, KInt length);
    KStringPtr impl_Curl_Unescape(const KStringPtr& string, KInt length, KNativePointer outlength);

#endif // CURL_INTEROP_H