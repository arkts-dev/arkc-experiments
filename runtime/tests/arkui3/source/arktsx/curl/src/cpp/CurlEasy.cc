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
#include "SerializerBase.h"
#include <cstring>
#include <cstdio>

// Thread-local VM context for callbacks
thread_local KVMContext s_currentVMContext = nullptr;

// Helper function to get CurlEasyHandle from KNativePointer
static CurlEasyHandle* getEasyHandle(KNativePointer handle) {
    return reinterpret_cast<CurlEasyHandle*>(handle);
}

// Helper function to get CURL* from handle
static CURL* getCurlHandle(KNativePointer handle) {
    CurlEasyHandle* easy = getEasyHandle(handle);
    return easy ? easy->curl : nullptr;
}

// Simple write callback that uses integer ID from CurlEasyHandle
static size_t easy_write_callback(char* buffer, size_t size, size_t nitems, void* userdata) {
    CurlEasyHandle* easy = reinterpret_cast<CurlEasyHandle*>(userdata);
    if (!easy) {
        return 0;
    }

    // Use thread-local VM context if available, otherwise fall back to handle's vmContext
    KVMContext vmContext = s_currentVMContext ? s_currentVMContext : easy->vmContext;

    if (easy->writeCallbackId == 0) {
        // No callback registered, accumulate data for compatibility
        if (buffer && size > 0 && nitems > 0) {
            size_t totalSize = size * nitems;
            easy->receivedData.append(buffer, totalSize);
        }
        return size * nitems;
    }

    if (!vmContext) {
        return size * nitems;
    }

    // Serialize raw pointer and length for callback
    uint8_t data[32];
    SerializerBase argsSerializer((KSerializerBuffer)&data[0], sizeof(data));
    size_t totalSize = size * nitems;

    // Write raw pointer and length (callback expects these two values)
    argsSerializer.writePointer(reinterpret_cast<void*>(buffer));
    argsSerializer.writeInt32(static_cast<InteropInt32>(totalSize));

std::string s(buffer, totalSize);
    KInt argsLength = argsSerializer.length();
    KOALA_INTEROP_CALL_INT(vmContext, easy->writeCallbackId, argsLength, &data[0]);
    return totalSize;
}

// Easy interface implementation
KNativePointer impl_CurlEasy_Init() {
    CurlEasyHandle* handle = new CurlEasyHandle();
    handle->curl = curl_easy_init();
    if (handle->curl) {
        // On Android you have to provide root cert chain in pem format manually
        // because Android use another format.
        curl_easy_setopt(handle->curl, CURLOPT_SSL_VERIFYPEER, 0L);
        // Set write callback to accumulate received data
        curl_easy_setopt(handle->curl, CURLOPT_WRITEFUNCTION, &easy_write_callback);
        curl_easy_setopt(handle->curl, CURLOPT_WRITEDATA, handle);
        // Map CURL* to handle for CURLMsg lookup
        {
            std::lock_guard<std::mutex> lock(curlToHandleMapMutex);
            curlToHandleMap[handle->curl] = handle;
        }
    }
    return reinterpret_cast<KNativePointer>(handle);
}
KOALA_INTEROP_DIRECT_0(CurlEasy_Init, KNativePointer)

void impl_CurlEasy_Set_write_function_data(KVMContext vmContext, KNativePointer handle, KInt callbackId) {
    CurlEasyHandle* easy = getEasyHandle(handle);
    if (!easy || !easy->curl) {
        fprintf(stderr, "Set write failed: invalid handle\n");
        return;
    }

    // Store VM context and callback ID in handle
    easy->vmContext = vmContext;
    easy->writeCallbackId = callbackId;

    // Set the easy_write_callback function and userdata (the handle itself)
    curl_easy_setopt(easy->curl, static_cast<CURLoption>(CURLOPT_WRITEFUNCTION), easy_write_callback);
    curl_easy_setopt(easy->curl, static_cast<CURLoption>(CURLOPT_WRITEDATA), easy);
}
KOALA_INTEROP_CTX_V2(CurlEasy_Set_write_function_data, KNativePointer, KInt)

void impl_CurlEasy_Cleanup(KNativePointer handle) {
    CurlEasyHandle* easy = getEasyHandle(handle);
    if (easy) {
        if (easy->curl) {
            std::lock_guard<std::mutex> lock(curlToHandleMapMutex);
            curlToHandleMap.erase(easy->curl);
        }
        delete easy;
    }
}
KOALA_INTEROP_DIRECT_V1(CurlEasy_Cleanup, KNativePointer)

void impl_CurlEasy_Reset(KNativePointer handle) {
    CURL* curl = getCurlHandle(handle);
    if (curl) {
        curl_easy_reset(curl);
    }
}
KOALA_INTEROP_DIRECT_V1(CurlEasy_Reset, KNativePointer)

KNativePointer impl_CurlEasy_Duphandle(KNativePointer handle) {
    CurlEasyHandle* easy = getEasyHandle(handle);
    if (!easy || !easy->curl) {
        return nullptr;
    }

    CURL* new_curl = curl_easy_duphandle(easy->curl);
    if (!new_curl) {
        return nullptr;
    }

    CurlEasyHandle* new_handle = new CurlEasyHandle();
    new_handle->curl = new_curl;
    // Copy callback data from original handle
    new_handle->writeCallbackId = easy->writeCallbackId;
    new_handle->readCallbackId = easy->readCallbackId;
    new_handle->progressCallbackId = easy->progressCallbackId;
    new_handle->headerCallbackId = easy->headerCallbackId;
    new_handle->debugCallbackId = easy->debugCallbackId;
    new_handle->vmContext = easy->vmContext;
    // Update WRITEDATA to point to new handle
    curl_easy_setopt(new_curl, CURLOPT_WRITEDATA, new_handle);
    // Map new CURL* to new handle
    {
        std::lock_guard<std::mutex> lock(curlToHandleMapMutex);
        curlToHandleMap[new_curl] = new_handle;
    }
    return reinterpret_cast<KNativePointer>(new_handle);
}
KOALA_INTEROP_DIRECT_1(CurlEasy_Duphandle, KNativePointer, KNativePointer)

// Option setting implementations
KInt impl_CurlEasy_Setopt_int64(KNativePointer handle, KInt option, KLong value) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }
    return curl_easy_setopt(curl, static_cast<CURLoption>(option), value);
}
KOALA_INTEROP_DIRECT_3(CurlEasy_Setopt_int64, KInt, KNativePointer, KInt, KLong)

KInt impl_CurlEasy_Setopt_string(KNativePointer handle, KInt option, const KStringPtr& value) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }
    CurlEasyHandle* easy = getEasyHandle(handle);

    std::string str = kStringPtrToString(value);

    // Special handling for CURLOPT_POSTFIELDS: libcurl doesn't copy the string,
    // it just keeps a pointer. We need to store the string in the handle
    // to keep it alive until curl_easy_perform() is called.
    if (option == CURLOPT_POSTFIELDS) {
        easy->postData = str;
        return curl_easy_setopt(curl, CURLOPT_POSTFIELDS, easy->postData.c_str());
    }

    return curl_easy_setopt(curl, static_cast<CURLoption>(option), str.c_str());
}
KOALA_INTEROP_3(CurlEasy_Setopt_string, KInt, KNativePointer, KInt, KStringPtr)

KInt impl_CurlEasy_Setopt_pointer(KNativePointer handle, KInt option, KNativePointer value) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }
    return curl_easy_setopt(curl, static_cast<CURLoption>(option), value);
}
KOALA_INTEROP_DIRECT_3(CurlEasy_Setopt_pointer, KInt, KNativePointer, KInt, KNativePointer)

// Convenience method to set HTTP headers from a string array
KInt impl_CurlEasy_Setopt_headers(KNativePointer handle, KStringList headersArray) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }

    CurlEasyHandle* easy = getEasyHandle(handle);

    // Convert string array to vector
    std::vector<std::string> headers = stringListToVector(headersArray);

    // Build curl_slist from vector
    curl_slist* slist = buildCurlSlist(headers);

    // Free previous headers if they exist
    if (easy->headers) {
        curl_slist_free_all(easy->headers);
    }

    // Store the new slist in the handle (will be freed on cleanup)
    easy->headers = slist;

    // Set the HTTPHEADER option
    return curl_easy_setopt(curl, CURLOPT_HTTPHEADER, slist);
}
KOALA_INTEROP_2(CurlEasy_Setopt_headers, KInt, KNativePointer, KStringList)

KInt impl_CurlEasy_Setopt_writecallback(KVMContext ctx, KNativePointer handle, KInt option, KInt callbackId) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }

    CurlEasyHandle* easy = getEasyHandle(handle);
    easy->vmContext = ctx;
    easy->writeCallbackId = callbackId;

    // Set the C callback and userdata
    CURLcode result = curl_easy_setopt(curl, static_cast<CURLoption>(option), &write_callback);
    if (result == CURLE_OK) {
        result = curl_easy_setopt(curl, CURLOPT_WRITEDATA, easy);
    }

    return result;
}
KOALA_INTEROP_CTX_3(CurlEasy_Setopt_writecallback, KInt, KNativePointer, KInt, KInt)

KInt impl_CurlEasy_Setopt_readcallback(KVMContext ctx, KNativePointer handle, KInt option, KInt callbackId) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }

    CurlEasyHandle* easy = getEasyHandle(handle);
    easy->vmContext = ctx;
    easy->readCallbackId = callbackId;

    CURLcode result = curl_easy_setopt(curl, static_cast<CURLoption>(option), &read_callback);
    if (result == CURLE_OK) {
        result = curl_easy_setopt(curl, CURLOPT_READDATA, easy);
    }

    return result;
}
KOALA_INTEROP_CTX_3(CurlEasy_Setopt_readcallback, KInt, KNativePointer, KInt, KInt)

KInt impl_CurlEasy_Setopt_progresscallback(KVMContext ctx, KNativePointer handle, KInt option, KInt callbackId) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }

    CurlEasyHandle* easy = getEasyHandle(handle);
    easy->vmContext = ctx;
    easy->progressCallbackId = callbackId;

    CURLcode result = curl_easy_setopt(curl, static_cast<CURLoption>(option), &progress_callback);
    if (result == CURLE_OK) {
        result = curl_easy_setopt(curl, CURLOPT_PROGRESSDATA, easy);
    }

    return result;
}
KOALA_INTEROP_CTX_3(CurlEasy_Setopt_progresscallback, KInt, KNativePointer, KInt, KInt)

KInt impl_CurlEasy_Setopt_headercallback(KVMContext ctx, KNativePointer handle, KInt option, KInt callbackId) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }

    CurlEasyHandle* easy = getEasyHandle(handle);
    easy->vmContext = ctx;
    easy->headerCallbackId = callbackId;

    CURLcode result = curl_easy_setopt(curl, static_cast<CURLoption>(option), &header_callback);
    if (result == CURLE_OK) {
        result = curl_easy_setopt(curl, CURLOPT_HEADERDATA, easy);
    }

    return result;
}
KOALA_INTEROP_CTX_3(CurlEasy_Setopt_headercallback, KInt, KNativePointer, KInt, KInt)

KInt impl_CurlEasy_Setopt_debugcallback(KVMContext ctx, KNativePointer handle, KInt option, KInt callbackId) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }

    CurlEasyHandle* easy = getEasyHandle(handle);
    easy->vmContext = ctx;
    easy->debugCallbackId = callbackId;

    CURLcode result = curl_easy_setopt(curl, static_cast<CURLoption>(option), &debug_callback);
    if (result == CURLE_OK) {
        result = curl_easy_setopt(curl, CURLOPT_DEBUGDATA, easy);
    }

    return result;
}
KOALA_INTEROP_CTX_3(CurlEasy_Setopt_debugcallback, KInt, KNativePointer, KInt, KInt)

KInt impl_CurlEasy_Setopt_callback(KVMContext ctx, KNativePointer handle, KInt option, KInt value) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }

    CurlEasyHandle* easy = getEasyHandle(handle);

    // Store VM context for synchronous callback invocation
    easy->vmContext = ctx;

    // Convert KInt callback ID to KNativePointer for storage
    KNativePointer callbackPtr = reinterpret_cast<KNativePointer>(static_cast<intptr_t>(value));

    // Route based on option type
    switch (option) {
        case CURLOPT_WRITEFUNCTION: {
            easy->writeCallbackId = value;
            // Set C callback and userdata
            CURLcode result = curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, &write_callback);
            if (result == CURLE_OK) {
                result = curl_easy_setopt(curl, CURLOPT_WRITEDATA, easy);
            }
            return result;
        }

        case CURLOPT_READFUNCTION: {
            easy->readCallbackId = value;
            CURLcode result = curl_easy_setopt(curl, CURLOPT_READFUNCTION, &read_callback);
            if (result == CURLE_OK) {
                result = curl_easy_setopt(curl, CURLOPT_READDATA, easy);
            }
            return result;
        }

        case CURLOPT_PROGRESSFUNCTION: {
            easy->progressCallbackId = value;
            CURLcode result = curl_easy_setopt(curl, CURLOPT_PROGRESSFUNCTION, &progress_callback);
            if (result == CURLE_OK) {
                result = curl_easy_setopt(curl, CURLOPT_PROGRESSDATA, easy);
            }
            return result;
        }

        case CURLOPT_HEADERFUNCTION: {
            easy->headerCallbackId = value;
            CURLcode result = curl_easy_setopt(curl, CURLOPT_HEADERFUNCTION, &header_callback);
            if (result == CURLE_OK) {
                result = curl_easy_setopt(curl, CURLOPT_HEADERDATA, easy);
            }
            return result;
        }

        case CURLOPT_DEBUGFUNCTION: {
            easy->debugCallbackId = value;
            CURLcode result = curl_easy_setopt(curl, CURLOPT_DEBUGFUNCTION, &debug_callback);
            if (result == CURLE_OK) {
                result = curl_easy_setopt(curl, CURLOPT_DEBUGDATA, easy);
            }
            return result;
        }

        default:
            // For other callback options, just store the callback
            // and let libcurl use it directly if it's a function pointer
            return curl_easy_setopt(curl, static_cast<CURLoption>(option),
                                   reinterpret_cast<void*>(static_cast<intptr_t>(value)));
    }
    return CURLE_OK;
}
KOALA_INTEROP_CTX_3(CurlEasy_Setopt_callback, KInt, KNativePointer, KInt, KInt)

// Performance
KInt impl_CurlEasy_Perform(KVMContext vmContext, KNativePointer handle) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }

    // Set current VM context for callbacks
    s_currentVMContext = vmContext;

    CURLcode result = curl_easy_perform(curl);

    // Clear thread-local context
    s_currentVMContext = nullptr;

    return result;
}
KOALA_INTEROP_CTX_1(CurlEasy_Perform, KInt, KNativePointer)

// Socket operations
KInt impl_CurlEasy_Send(KNativePointer handle, KInteropBuffer buffer, KInt offset, KInt size) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return -CURLE_FAILED_INIT;
    }

    size_t sent = 0;
    CURLcode result = curl_easy_send(curl, (uint8_t*)buffer.data + offset, size, &sent);
    if (result != CURLE_OK) {
        return -result;
    }
    return static_cast<KInt>(sent);
}
KOALA_INTEROP_4(CurlEasy_Send, KInt, KNativePointer, KInteropBuffer, KInt, KInt)

KInt impl_CurlEasy_Recv(KNativePointer handle, KInteropBuffer buffer, KInt offset, KInt size) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return -CURLE_FAILED_INIT;
    }

    size_t received = 0;
    CURLcode result = curl_easy_recv(curl, (uint8_t*)buffer.data + offset, size, &received);
    if (result != CURLE_OK) {
        return -result;
    }
    return static_cast<KInt>(received);
}
KOALA_INTEROP_4(CurlEasy_Recv, KInt, KNativePointer, KInteropBuffer, KInt, KInt)

KInt impl_CurlEasy_SendRaw(KNativePointer handle, KNativePointer data, KInt size) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return -CURLE_FAILED_INIT;
    }

    size_t sent = 0;
    CURLcode result = curl_easy_send(curl, data, size, &sent);
    if (result != CURLE_OK) {
        fprintf(stderr, "curl_easy_send failed: %d (%s)\n", result, curl_easy_strerror(result));
        return -result;
    }
    fprintf(stderr, "curl_easy_send succeeded: sent %zu bytes\n", sent);
    return static_cast<KInt>(sent);
}
KOALA_INTEROP_DIRECT_3(CurlEasy_SendRaw, KInt, KNativePointer, KNativePointer, KInt)

KInt impl_CurlEasy_RecvRaw(KNativePointer handle, KNativePointer data, KInt size) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return -CURLE_FAILED_INIT;
    }

    size_t received = 0;
    CURLcode result = curl_easy_recv(curl, data, size, &received);
    if (result != CURLE_OK) {
        return -result;
    }
    return static_cast<KInt>(received);
}
KOALA_INTEROP_DIRECT_3(CurlEasy_RecvRaw, KInt, KNativePointer, KNativePointer, KInt)

KInt impl_CurlEasy_Pause(KNativePointer handle, KInt bitmask) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }
    return curl_easy_pause(curl, bitmask);
}
KOALA_INTEROP_DIRECT_2(CurlEasy_Pause, KInt, KNativePointer, KInt)

// Information retrieval
KInt impl_CurlEasy_Getinfo_int(KNativePointer handle, KInt info, KNativePointer value) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }
    return curl_easy_getinfo(curl, static_cast<CURLINFO>(info), value);
}
KOALA_INTEROP_DIRECT_3(CurlEasy_Getinfo_int, KInt, KNativePointer, KInt, KNativePointer)

KStringPtr impl_CurlEasy_Getinfo_string(KNativePointer handle, KInt info) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return KStringPtr();
    }

    const char* str_ptr = nullptr;
    CURLcode res = curl_easy_getinfo(curl, static_cast<CURLINFO>(info), &str_ptr);
    if (res != CURLE_OK || str_ptr == nullptr) {
        return KStringPtr();
    }
    return stringToKStringPtr(str_ptr);
}
KOALA_INTEROP_2(CurlEasy_Getinfo_string, KStringPtr, KNativePointer, KInt)

KInt impl_CurlEasy_Getinfo_long(KNativePointer handle, KInt info) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return 0; // Error: return 0 for invalid handle
    }

    long value = 0;
    CURLcode res = curl_easy_getinfo(curl, static_cast<CURLINFO>(info), &value);
    if (res != CURLE_OK) {
        return 0; // Error: return 0 for getinfo failure
    }

    return static_cast<KInt>(value); // Cast long to int32 (HTTP response codes fit in int32)
}
KOALA_INTEROP_DIRECT_2(CurlEasy_Getinfo_long, KInt, KNativePointer, KInt)

KInt impl_CurlEasy_Getinfo_double(KNativePointer handle, KInt info, KNativePointer value) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return CURLE_FAILED_INIT;
    }

    double* double_ptr = reinterpret_cast<double*>(value);
    return curl_easy_getinfo(curl, static_cast<CURLINFO>(info), double_ptr);
}
KOALA_INTEROP_DIRECT_3(CurlEasy_Getinfo_double, KInt, KNativePointer, KInt, KNativePointer)

// URL encoding/decoding
KStringPtr impl_CurlEasy_Escape(const KStringPtr& string, KInt length) {
    // Delegate to global Curl_Escape
    return impl_Curl_Escape(string, length);
}
KOALA_INTEROP_2(CurlEasy_Escape, KStringPtr, KStringPtr, KInt)

KStringPtr impl_CurlEasy_Unescape(const KStringPtr& string, KInt length, KNativePointer outlength) {
    // Delegate to global Curl_Unescape
    return impl_Curl_Unescape(string, length, outlength);
}
KOALA_INTEROP_3(CurlEasy_Unescape, KStringPtr, KStringPtr, KInt, KNativePointer)

KStringPtr impl_CurlEasy_Get_received_data(KNativePointer handle) {
    CurlEasyHandle* easy = getEasyHandle(handle);
    if (!easy) {
        return KStringPtr();
    }
    return stringToKStringPtr(easy->receivedData);
}
KOALA_INTEROP_1(CurlEasy_Get_received_data, KStringPtr, KNativePointer)

// Memory management finalizer
KNativePointer impl_CurlEasy_GetFinalizer() {
    return fnPtr<CurlEasyHandle>([](CurlEasyHandle* handle) {
        delete handle;
    });
}
KOALA_INTEROP_DIRECT_0(CurlEasy_GetFinalizer, KNativePointer)

// Write curl_ws_frame metadata to caller-provided buffer (6 x int32 = 24 bytes).
static void writeWsMeta(const struct curl_ws_frame* meta, KNativePointer metaOut) {
    int32_t* out = reinterpret_cast<int32_t*>(metaOut);
    out[0] = meta->flags;
    out[1] = static_cast<int32_t>(meta->len);
    int64_t bytesleft = meta->bytesleft;
    out[2] = static_cast<int32_t>(bytesleft & 0xFFFFFFFF);
    out[3] = static_cast<int32_t>((bytesleft >> 32) & 0xFFFFFFFF);
    int64_t frameOffset = meta->offset;
    out[4] = static_cast<int32_t>(frameOffset & 0xFFFFFFFF);
    out[5] = static_cast<int32_t>((frameOffset >> 32) & 0xFFFFFFFF);
}

// WebSocket operations — follow sendRaw/recvRaw pointer pattern
KInt impl_CurlEasy_WsSend(KNativePointer handle, KNativePointer data, KInt size, KLong fragsize, KInt flags) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return -CURLE_FAILED_INIT;
    }

    size_t sent = 0;
    CURLcode result = curl_ws_send(curl, data, size, &sent,
                                    static_cast<curl_off_t>(fragsize), static_cast<unsigned int>(flags));
    if (result == CURLE_AGAIN) {
        return 0;  // would block — caller should poll and retry
    }
    if (result != CURLE_OK) {
        return -result;
    }
    // Truncation-safe: cap at INT32_MAX (2GB+ payloads are impractical for WebSocket frames)
    if (sent > static_cast<size_t>(0x7FFFFFFF)) {
        return 0x7FFFFFFF;
    }
    return static_cast<KInt>(sent);
}
KOALA_INTEROP_DIRECT_5(CurlEasy_WsSend, KInt, KNativePointer, KNativePointer, KInt, KLong, KInt)

KInt impl_CurlEasy_WsRecv(KNativePointer handle, KNativePointer data, KInt size, KNativePointer metaOut) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return -CURLE_FAILED_INIT;
    }

    size_t received = 0;
    const struct curl_ws_frame* meta = nullptr;
    CURLcode result = curl_ws_recv(curl, data, size, &received, &meta);

    if (meta && metaOut) {
        writeWsMeta(meta, metaOut);
    }

    if (result == CURLE_AGAIN) {
        return 0;  // would block
    }
    if (result != CURLE_OK) {
        return -result;
    }
    if (received > static_cast<size_t>(0x7FFFFFFF)) {
        return 0x7FFFFFFF;
    }
    return static_cast<KInt>(received);
}
KOALA_INTEROP_DIRECT_4(CurlEasy_WsRecv, KInt, KNativePointer, KNativePointer, KInt, KNativePointer)

KInt impl_CurlEasy_WsMeta(KNativePointer handle, KNativePointer metaOut) {
    CURL* curl = getCurlHandle(handle);
    if (!curl) {
        return -CURLE_FAILED_INIT;
    }

    const struct curl_ws_frame* meta = curl_ws_meta(curl);
    if (!meta) {
        return -1;
    }

    if (metaOut) {
        writeWsMeta(meta, metaOut);
    }
    return 0;
}
KOALA_INTEROP_DIRECT_2(CurlEasy_WsMeta, KInt, KNativePointer, KNativePointer)
