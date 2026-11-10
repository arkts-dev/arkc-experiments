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

import { wrapCallback, DeserializerBase, KSerializerBuffer, InteropNativeModule, pointer } from "@koalaui/interop"
import { DirectBuffer } from "arktsx.io"

// Callback kind constants matching curl-interop.h
const KIND_CURL_WRITE = 1000
const KIND_CURL_READ = 1001
const KIND_CURL_PROGRESS = 1002
const KIND_CURL_HEADER = 1003
const KIND_CURL_DEBUG = 1004

/**
 * Creates a wrapped write callback for use with CURLOPT_WRITEFUNCTION.
 * The returned callback ID can be passed to CurlEasy.setopt_callback().
 *
 * @param callback ArkTS callback function with signature:
 *   (rawData: pointer, size: int) => int
 * @returns Callback ID for use with setopt_callback
 */
export function createWriteCallback(
    callback: (rawData: pointer, size: int) => int
): int {
    const wrappedCallback = (args: long, length: int): int => {
        try {
            if (!args || length <= 0) {
                return 0
            }

            // Deserialize arguments from buffer
            const deserializer = new DeserializerBase(args, length)

            // Read raw pointer and length (no string copy in serialization buffer)
            const rawData = deserializer.readPointer()
            const totalSize = deserializer.readInt32()

            // Call the actual write callback with the decoded data
            const result = callback(rawData, totalSize)
            // Return result (should be number of bytes processed)
            return result
        } catch (e) {
            console.log(`Error in write callback: ${e} ${e.stack}`)
            return 0
        }
    }

    // Wrap with autoDisposable: false to prevent premature disposal
    return wrapCallback(wrappedCallback, false)
}

/**
 * Creates a wrapped read callback for use with CURLOPT_READFUNCTION.
 * The returned callback ID can be passed to CurlEasy.setopt_callback().
 *
 * @param callback ArkTS callback function with signature:
 *   (bufferPointer: pointer, totalSize: number) => int
 * @returns Callback ID for use with setopt_callback
 */
export function createReadCallback(
    callback: (bufferPointer: pointer, totalSize: number) => int
): int {
    const wrappedCallback = (args: long, length: int): int => {
        if (!args || length <= 0) {
            return 0
        }

        // Deserialize arguments from buffer
        const deserializer = new DeserializerBase(args, length)

        // Read raw pointer and length (no string copy in serialization buffer)
        const rawData = deserializer.readPointer()
        const totalSize = deserializer.readInt32()

        // Pass raw pointer to callback for writing
        return callback(rawData, totalSize)
    }

    // Wrap with autoDisposable: false to prevent premature disposal
    return wrapCallback(wrappedCallback, false)
}

/**
 * Creates a wrapped progress callback for use with CURLOPT_PROGRESSFUNCTION.
 * The returned callback ID can be passed to CurlEasy.setopt_callback().
 *
 * @param callback ArkTS callback function with signature:
 *   (dltotal: number, dlnow: number, ultotal: number, ulnow: number) => int
 * @returns Callback ID for use with setopt_callback
 */
export function createProgressCallback(
    callback: (dltotal: number, dlnow: number, ultotal: number, ulnow: number) => int
): int {
    const wrappedCallback = (args: long, length: int): int => {

        if (!args || length <= 0) {
            return 0
        }

        // Deserialize arguments from buffer
        const deserializer = new DeserializerBase(args, length)

        // Read progress values
        const dltotal = deserializer.readFloat64()
        const dlnow = deserializer.readFloat64()
        const ultotal = deserializer.readFloat64()
        const ulnow = deserializer.readFloat64()

        // Call the actual progress callback with the deserialized data
        return callback(dltotal, dlnow, ultotal, ulnow)
    }

    // Wrap with autoDisposable: false to prevent premature disposal
    return wrapCallback(wrappedCallback, false)
}

/**
 * Creates a wrapped header callback for use with CURLOPT_HEADERFUNCTION.
 * The returned callback ID can be passed to CurlEasy.setopt_callback().
 *
 * @param callback ArkTS callback function with signature:
 *   (header: string, size: number, nitems: number) => int
 * @returns Callback ID for use with setopt_callback
 */
export function createHeaderCallback(
    callback: (header: string, totalSize: number) => int
): int {
    const wrappedCallback = (args: long, length: int): int => {
        if (!args || length <= 0) {
            return 0
        }

        // Deserialize arguments from buffer
        const deserializer = new DeserializerBase(args, length)

        // Read raw pointer and length (no string copy in serialization buffer)
        const rawData = deserializer.readPointer()
        const totalSize = deserializer.readInt32()

        // Decode UTF-8 string from raw pointer
        let header = ""
        if (totalSize > 0 && rawData != 0) {
            header = InteropNativeModule._Utf8ToString(rawData as KSerializerBuffer, 0, totalSize)
        }

        // Call the actual header callback with the decoded data
        const result = callback(header, totalSize)
        // Return result (should be number of bytes processed)
        return result
    }

    // Wrap with autoDisposable: false to prevent premature disposal
    return wrapCallback(wrappedCallback, false)
}

/**
 * Creates a wrapped debug callback for use with CURLOPT_DEBUGFUNCTION.
 * The returned callback ID can be passed to CurlEasy.setopt_callback().
 *
 * @param callback ArkTS callback function with signature:
 *   (type: number, data: string, size: number) => int
 * @returns Callback ID for use with setopt_callback
 */
export function createDebugCallback(
    callback: (type: number, data: string, size: number) => int
): int {
    const wrappedCallback = (args: long, length: int): int => {
        if (!args || length <= 0) {
            return 0
        }

        // Deserialize arguments from buffer
        const deserializer = new DeserializerBase(args, length)

        // Read handle pointer (ignore)
        const handle = deserializer.readPointer()
        // Read type
        const type = deserializer.readInt32()
        // Read debug data pointer and size (no string copy in serialization buffer)
        const rawData = deserializer.readPointer()
        const size = deserializer.readInt64()

        // Decode UTF-8 string from raw pointer
        let data = ""
        if (size > 0 && rawData != 0) {
            data = InteropNativeModule._Utf8ToString(rawData as KSerializerBuffer, 0, size.toInt())
        }

        // Call the actual debug callback with the decoded data
        return callback(type, data, size)
    }

    // Wrap with autoDisposable: false to prevent premature disposal
    return wrapCallback(wrappedCallback, false)
}