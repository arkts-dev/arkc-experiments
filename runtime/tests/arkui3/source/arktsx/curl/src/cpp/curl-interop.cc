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
#include "DeserializerBase.h"
#include "ani/convertors-ani.h"

// Map CURL* to CurlEasyHandle*
std::map<CURL*, CurlEasyHandle*> curlToHandleMap;
std::mutex curlToHandleMapMutex;

// Declare callCallback from common-interop.cpp
int32_t callCallback(KVMContext context, int32_t methodId, uint8_t* argsData, int32_t argsLength);


// Register classpath for CurlNativeModule
KOALA_ANI_INTEROP_MODULE_CLASSPATH(CurlNativeModule, "arktsx.curl.generated.framework.CurlNativeModule")

// Helper to call ArkTS callback synchronously
static int32_t callArktsCallbackSync(KVMContext vmContext, int32_t callbackId, int32_t argsLength, uint8_t* argsData) {
    KOALA_INTEROP_CALL_INT(vmContext, callbackId, argsLength, argsData);
}

// Helper function to call ArkTS write callback synchronously
size_t callArktsWriteCallback(KVMContext vmContext, KInt callbackId, char* buffer, size_t size, size_t nitems) {
    size_t totalSize = size * nitems;
    if (!vmContext) {
        return totalSize;
    }

    // Create callback buffer
    CallbackBuffer callbackBuffer = {{}, {}};

    // Hold the callback resource
    const InteropCallbackResource callbackResourceSelf = {callbackId, holdManagedCallbackResource, releaseManagedCallbackResource};
    callbackBuffer.resourceHolder.holdCallbackResource(&callbackResourceSelf);

    // Serialize arguments - raw pointer and length (no string copy)
    SerializerBase argsSerializer((KSerializerBuffer)&callbackBuffer.buffer, sizeof(callbackBuffer.buffer), &callbackBuffer.resourceHolder);

    // Write raw pointer and length
    argsSerializer.writePointer(reinterpret_cast<void*>(buffer));
    argsSerializer.writeInt32(static_cast<InteropInt32>(totalSize));

    // Get serialized buffer length
    KInt argsLength = argsSerializer.length();
    KSerializerBuffer argsData = (KSerializerBuffer)&callbackBuffer.buffer;

    // Call callback synchronously using ANI macro
    callArktsCallbackSync(vmContext, callbackId, argsLength, reinterpret_cast<uint8_t*>(argsData));
    return totalSize;
}

size_t callArktsReadCallback(KVMContext vmContext, KInt callbackId, char* buffer, size_t size, size_t nitems) {
    if (!callbackId || !vmContext) {
        return 0;
    }

    // Create callback buffer
    CallbackBuffer callbackBuffer = {{}, {}};

    // Hold the callback resource
    const InteropCallbackResource callbackResourceSelf = {callbackId, holdManagedCallbackResource, releaseManagedCallbackResource};
    callbackBuffer.resourceHolder.holdCallbackResource(&callbackResourceSelf);

    // Serialize arguments - raw pointer and length (no string copy)
    SerializerBase argsSerializer((KSerializerBuffer)&callbackBuffer.buffer, sizeof(callbackBuffer.buffer), &callbackBuffer.resourceHolder);

    size_t totalSize = size * nitems;
    // Write raw pointer and length
    argsSerializer.writePointer(reinterpret_cast<void*>(buffer));
    argsSerializer.writeInt32(static_cast<InteropInt32>(totalSize));

    // Get serialized buffer length
    KInt argsLength = argsSerializer.length();
    KSerializerBuffer argsData = (KSerializerBuffer)&callbackBuffer.buffer;

    // Call callback synchronously using ANI macro
    int32_t result = callArktsCallbackSync(vmContext, callbackId, argsLength, reinterpret_cast<uint8_t*>(argsData));
    return static_cast<size_t>(result);
}

int callArktsProgressCallback(KVMContext vmContext, KInt callbackId, double dltotal, double dlnow, double ultotal, double ulnow) {
    if (!callbackId || !vmContext) {
        return 0;
    }

    // Create callback buffer
    CallbackBuffer callbackBuffer = {{}, {}};

    // Hold the callback resource
    const InteropCallbackResource callbackResourceSelf = {callbackId, holdManagedCallbackResource, releaseManagedCallbackResource};
    callbackBuffer.resourceHolder.holdCallbackResource(&callbackResourceSelf);

    // Serialize arguments - only progress values
    SerializerBase argsSerializer((KSerializerBuffer)&callbackBuffer.buffer, sizeof(callbackBuffer.buffer), &callbackBuffer.resourceHolder);

    argsSerializer.writeFloat64(dltotal);
    argsSerializer.writeFloat64(dlnow);
    argsSerializer.writeFloat64(ultotal);
    argsSerializer.writeFloat64(ulnow);

    // Get serialized buffer length
    KInt argsLength = argsSerializer.length();
    KSerializerBuffer argsData = (KSerializerBuffer)&callbackBuffer.buffer;

    // Call callback synchronously using ANI macro
    int32_t result = callArktsCallbackSync(vmContext, callbackId, argsLength, reinterpret_cast<uint8_t*>(argsData));
    return static_cast<int>(result);
}

size_t callArktsHeaderCallback(KVMContext vmContext, KInt callbackId, char* buffer, size_t size, size_t nitems) {
    if (!callbackId || !vmContext) {
        return 0;
    }

    // Create callback buffer
    CallbackBuffer callbackBuffer = {{}, {}};

    // Hold the callback resource
    const InteropCallbackResource callbackResourceSelf = {callbackId, holdManagedCallbackResource, releaseManagedCallbackResource};
    callbackBuffer.resourceHolder.holdCallbackResource(&callbackResourceSelf);

    // Serialize arguments - raw pointer and length (no string copy)
    SerializerBase argsSerializer((KSerializerBuffer)&callbackBuffer.buffer, sizeof(callbackBuffer.buffer), &callbackBuffer.resourceHolder);

    size_t totalSize = size * nitems;
    // Write raw pointer and length
    argsSerializer.writePointer(reinterpret_cast<void*>(buffer));
    argsSerializer.writeInt32(static_cast<InteropInt32>(totalSize));

    // Get serialized buffer length
    KInt argsLength = argsSerializer.length();
    KSerializerBuffer argsData = (KSerializerBuffer)&callbackBuffer.buffer;

    // Call callback synchronously using ANI macro
    int32_t result = callArktsCallbackSync(vmContext, callbackId, argsLength, reinterpret_cast<uint8_t*>(argsData));
    return static_cast<size_t>(result);
}

int callArktsDebugCallback(KVMContext vmContext, KInt callbackId, CURL* handle, curl_infotype type, char* data, size_t size) {
    if (!callbackId || !vmContext) {
        return 0;
    }

    // Create callback buffer
    CallbackBuffer callbackBuffer = {{}, {}};

    // Hold the callback resource
    const InteropCallbackResource callbackResourceSelf = {callbackId, holdManagedCallbackResource, releaseManagedCallbackResource};
    callbackBuffer.resourceHolder.holdCallbackResource(&callbackResourceSelf);

    // Serialize arguments - handle, type, raw pointer and length (no string copy)
    SerializerBase argsSerializer((KSerializerBuffer)&callbackBuffer.buffer, sizeof(callbackBuffer.buffer), &callbackBuffer.resourceHolder);

    // Write handle as pointer (could be null)
    argsSerializer.writePointer(handle);
    argsSerializer.writeInt32(static_cast<InteropInt32>(type));
    // Write raw pointer and length for debug data
    argsSerializer.writePointer(reinterpret_cast<void*>(data));
    argsSerializer.writeInt64(size);

    // Get serialized buffer length
    KInt argsLength = argsSerializer.length();
    KSerializerBuffer argsData = (KSerializerBuffer)&callbackBuffer.buffer;

    // Call callback synchronously using ANI macro
    int32_t result = callArktsCallbackSync(vmContext, callbackId, argsLength, reinterpret_cast<uint8_t*>(argsData));
    return static_cast<int>(result);
}

// Callback deserializer for curl module (sync version)
void deserializeAndCallCurlCallbackSync(KVMContext vmContext, KInt callbackKind, KSerializerBuffer argsData, KInt argsLength) {
    // This function is called from ArkTS when processing queued callback events
    // It should deserialize arguments and call the appropriate ArkTS callback

    // Create deserializer from the buffer
    DeserializerBase deserializer(argsData, argsLength);

    // Read callback kind (already passed as callbackKind parameter)
    // Read callback ID
    KInt callbackId = deserializer.readInt32();

    // Calculate remaining buffer after reading callbackId
    // The callback ID is 4 bytes (int32)
    // Remaining buffer starts after the callback ID
    KSerializerBuffer remainingData = argsData + 4;
    KInt remainingLength = argsLength - 4;

    // Call the callback with the VM context
    int32_t result = callCallback(vmContext, callbackId, reinterpret_cast<uint8_t*>(remainingData), remainingLength);

    // The result should be returned to libcurl, but we're in async callback
    // For now, ignore the result
    (void)result;
}

// Register callback caller during module initialization
static int registerCurlCallbacks() {
    SetCallbackCallerSync(CURL_API_KIND, deserializeAndCallCurlCallbackSync);
    return 0;
}

static int curlCallbacksRegistered = registerCurlCallbacks();

// C callback implementations that bridge to ArkTS callbacks

size_t write_callback(char* buffer, size_t size, size_t nitems, void* userdata) {
    CurlEasyHandle* handle = reinterpret_cast<CurlEasyHandle*>(userdata);
    if (!handle) {
        fprintf(stderr, "write_callback: null handle, returning 0\n");
        return 0;
    }

    // Accumulate received data for backward compatibility
    if (buffer && size > 0 && nitems > 0) {
        size_t totalSize = size * nitems;
        handle->receivedData.append(buffer, totalSize);
    }

    // If an ArkTS callback is registered, call it
    if (handle->writeCallbackId != 0) {
        size_t result = callArktsWriteCallback(handle->vmContext, handle->writeCallbackId, buffer, size, nitems);
        return result;
    }

    size_t result = size * nitems;
    return result;
}

size_t read_callback(char* buffer, size_t size, size_t nitems, void* userdata) {
    CurlEasyHandle* handle = reinterpret_cast<CurlEasyHandle*>(userdata);
    if (!handle || handle->readCallbackId == 0) {
        return 0;
    }

    // Get VM context from thread-local storage
    KVMContext vmContext = s_currentVMContext;
    if (!vmContext) {
        // No VM context available
        return 0;
    }

    // Call ArkTS callback
    size_t result = callArktsReadCallback(vmContext, handle->readCallbackId, buffer, size, nitems);
    return result;
}

int progress_callback(void* clientp, double dltotal, double dlnow, double ultotal, double ulnow) {
    CurlEasyHandle* handle = reinterpret_cast<CurlEasyHandle*>(clientp);
    if (!handle || handle->progressCallbackId == 0) {
        return 0;
    }

    // Get VM context from thread-local storage
    KVMContext vmContext = s_currentVMContext;
    if (!vmContext) {
        // No VM context available
        return 0;
    }

    callArktsProgressCallback(vmContext, handle->progressCallbackId, dltotal, dlnow, ultotal, ulnow);
    return 0;
}

size_t header_callback(char* buffer, size_t size, size_t nitems, void* userdata) {
    CurlEasyHandle* handle = reinterpret_cast<CurlEasyHandle*>(userdata);
    size_t total_size = size * nitems;
    if (!handle || handle->headerCallbackId == 0) {
        return total_size;
    }

    // Get VM context from thread-local storage
    KVMContext vmContext = s_currentVMContext;
    if (!vmContext) {
        // No VM context available
        return total_size;
    }

    // Call ArkTS callback
    callArktsHeaderCallback(vmContext, handle->headerCallbackId, buffer, size, nitems);
    return total_size;
}

int debug_callback(CURL* curl_handle, curl_infotype type, char* data, size_t size, void* userdata) {
    CurlEasyHandle* handle = reinterpret_cast<CurlEasyHandle*>(userdata);
    if (!handle || handle->debugCallbackId == 0) {
        return 0;
    }

    // Get VM context from thread-local storage
    KVMContext vmContext = s_currentVMContext;
    if (!vmContext) {
        // No VM context available
        return 0;
    }

    // Call ArkTS callback
    callArktsDebugCallback(vmContext, handle->debugCallbackId, curl_handle, type, data, size);
    return 0;
}

// Helper function to convert KStringList to std::vector<std::string>
std::vector<std::string> stringListToVector(KStringList strList) {
    std::vector<std::string> result;
    if (strList.strings == nullptr || strList.strings->size() == 0) {
        return result;
    }

    size_t count = strList.strings->size();
    result.reserve(count);

    for (size_t i = 0; i < count; i++) {
        const KStringPtr& kstr = strList.strings->data()[i];
        std::string str = kStringPtrToString(kstr);
        result.push_back(str);
    }

    return result;
}

// Helper function to build curl_slist from vector of strings
curl_slist* buildCurlSlist(const std::vector<std::string>& strings) {
    curl_slist* slist = nullptr;
    for (const auto& str : strings) {
        slist = curl_slist_append(slist, str.c_str());
    }
    return slist;
}