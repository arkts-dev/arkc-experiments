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

import { Curl, CurlEasy, CurlCode, CurlOption, CurlInfo, createWriteCallback } from 'arktsx.curl'
import { pointer } from "@koalaui/interop"

function mergeHeaders(defaults: string[], user?: string[]): string[] {
    const headerMap = new Map<string, string>();

    // Add defaults first
    for (const header of defaults) {
        const idx = header.indexOf(':');
        if (idx > 0) {
            const key = header.substring(0, idx).trim().toLowerCase();
            headerMap.set(key, header);
        }
    }

    // Override with user headers
    if (user) {
        for (const header of user) {
            const idx = header.indexOf(':');
            if (idx > 0) {
                const key = header.substring(0, idx).trim().toLowerCase();
                headerMap.set(key, header);
            }
        }
    }

    return Array.from(headerMap.values());
}

/**
 * Request initialization options for fetch()
 * Similar to JavaScript's RequestInit interface
 */
export interface RequestInit {
    // @SuppressWarnings("optional-interface-property")
    method?: string
    headers: string[]  // Headers as array of "Key: Value" strings (empty array if none)
    // @SuppressWarnings("optional-interface-property")
    body?: string
}

/**
 * HTTP Response object returned by fetch()
 * Similar to JavaScript's Response interface
 */
export class Response {
    status: int
    statusText: string
    body: string

    constructor(status: int, body: string) {
        this.status = status
        this.body = body
        this.statusText = this.getStatusText(status)
    }

    private getStatusText(status: int): string {
        switch (status) {
            case 200: return "OK"
            case 201: return "Created"
            case 204: return "No Content"
            case 400: return "Bad Request"
            case 401: return "Unauthorized"
            case 403: return "Forbidden"
            case 404: return "Not Found"
            case 500: return "Internal Server Error"
            case 502: return "Bad Gateway"
            case 503: return "Service Unavailable"
            default:
                if (status >= 100 && status < 200) return "Informational"
                if (status >= 200 && status < 300) return "Success"
                if (status >= 300 && status < 400) return "Redirection"
                if (status >= 400 && status < 500) return "Client Error"
                if (status >= 500 && status < 600) return "Server Error"
                return "Unknown"
        }
    }

    ok(): boolean {
        return this.status >= 200 && this.status < 300
    }

    text(): string {
        return this.body
    }
}

/**
 * HTTP fetch function
 * Similar to JavaScript's fetch() API
 *
 * @param url The URL to fetch
 * @param init Optional request initialization options
 * @returns Promise<Response> The HTTP response
 *
 * @example
 * // Simple GET request
 * const response = await fetch("https://api.example.com/data")
 * if (response.ok()) {
 *     const data = response.text()
 *     console.log(data)
 * }
 *
 * @example
 * // POST request with JSON body
 * const response = await fetch("https://api.example.com/data", {
 *     method: "POST",
 *     headers: ["Content-Type: application/json"],
 *     body: JSON.stringify({key: "value"})
 * })
 * const data = response.text()
 */
/* TODO: async */ export function fetch(url: string, init?: RequestInit): Response {
    // Initialize curl
    const initResult: int = Curl.global_init(0)
    if (initResult !== CurlCode.CURLE_OK.valueOf()) {
        console.error(`curl_global_init() failed: ${Curl.strerror(initResult)}`)
        return new Response(0, "")
    }

    let responseBody: string = ""
    let responseStatus: int = 0

    try {
        // Create easy handle
        const easy: CurlEasy = CurlEasy.init()

        try {
            // Set URL
            const setUrlResult: int = easy.setopt_string(CurlOption.URL, url)
            if (setUrlResult !== CurlCode.CURLE_OK.valueOf()) {
                console.error(`Failed to set URL: ${Curl.strerror(setUrlResult)}`)
                return new Response(0, "")
            }

            // Set method and body if provided
            const method = init?.method ?? "GET"
            if (method === "POST" || method === "PUT" || method === "PATCH") {
                const body = init?.body ?? ""
                const setPostResult: int = easy.setopt_string(CurlOption.POSTFIELDS, body)
                if (setPostResult !== CurlCode.CURLE_OK.valueOf()) {
                    console.error(`Failed to set body: ${Curl.strerror(setPostResult)}`)
                    return new Response(0, "")
                }
            }

            // Set headers with defaults (user headers override defaults)
            const defaultHeaders = [
                "User-Agent: Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
                "Accept: text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,image/apng,*/*;q=0.8,application/signed-exchange;v=b3;q=0.7",
                "Accept-Language: en-US,en;q=0.9"
            ];
            const headersArray: string[] = init !== undefined ? init.headers : [];

            const mergedHeaders = mergeHeaders(defaultHeaders, headersArray);
            const setHeadersResult: int = easy.setopt_headers(mergedHeaders);
            if (setHeadersResult !== CurlCode.CURLE_OK.valueOf()) {
                console.error(`Failed to set headers: ${Curl.strerror(setHeadersResult)}`);
                return new Response(0, "");
            }

            // Create write callback (required to capture response)
            const writeCallback = (data: pointer, totalSize: int): int => {
                return totalSize.toInt()
            }
            const callbackId: int = createWriteCallback(writeCallback)
            const setCallbackResult: int = easy.setopt_callback(CurlOption.WRITEFUNCTION, callbackId)
            if (setCallbackResult !== CurlCode.CURLE_OK.valueOf()) {
                console.error(`Failed to set write callback: ${Curl.strerror(setCallbackResult)}`)
                return new Response(0, "")
            }

            // Perform HTTP request
            const performResult: int = easy.perform()
            if (performResult !== CurlCode.CURLE_OK.valueOf()) {
                console.error(`curl_easy_perform() failed: ${Curl.strerror(performResult)}`)
                return new Response(0, "")
            }

            // Get HTTP response code
            const responseCode: long = easy.getinfo_long(CurlInfo.RESPONSE_CODE)
            responseStatus = responseCode.toInt()

            // Get response body
            responseBody = easy.get_received_data()

        } finally {
            easy.cleanup()
        }
    } finally {
        Curl.global_cleanup()
    }

    return new Response(responseStatus, responseBody)
}
