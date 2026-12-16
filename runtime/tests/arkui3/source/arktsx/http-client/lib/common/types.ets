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

import { DataBuffer, StringReader, ByteStream } from "arktsx.io"
import { BinaryReader } from "./binary-reader"

/**
 * Common HTTP client interface that can be implemented by different backends.
 */
export interface HttpClientInterface {
    // Basic request methods returning string response
    Get(url: string, options?: RequestOptions): Promise<HttpResponse>
    Post(url: string, body: string | UploadSource, options?: RequestOptions): Promise<HttpResponse>
    Put(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<HttpResponse>
    Patch(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<HttpResponse>
    Delete(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<HttpResponse>

    // Binary response variants
    GetBinary(url: string, options?: RequestOptions): Promise<BinaryHttpResponse>
    PostBinary(url: string, body: string | UploadSource, options?: RequestOptions): Promise<BinaryHttpResponse>
    PutBinary(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<BinaryHttpResponse>
    PatchBinary(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<BinaryHttpResponse>
    DeleteBinary(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<BinaryHttpResponse>

    // Generic request methods
    request(url: string, method?: string, options?: RequestOptions): Promise<HttpResponse>
    binaryRequest(url: string, method?: string, options?: RequestOptions): Promise<BinaryHttpResponse>

    // Server shutdown method to clean up resources
    shutdown(): void {}

    // WebSocket support (optional - implementations may throw if not supported)
    WebSocket(url: string, protocols?: string[], headers?: string[]): Promise<WebSocketStreamInterface>
}

/**
 * HTTP stream interface for streaming response data.
 * Implementations should extend ByteStream.
 */
export interface HttpStreamInterface {
    getStatusCode(): Promise<int>
    // complete() is internal, not part of public API
}

/**
 * Request options matching the existing RequestOptions interface
 */
export interface RequestOptions {
    // @SuppressWarnings("optional-interface-property")
    method?: string
    // @SuppressWarnings("optional-interface-property")
    body?: string | UploadSource
    // @SuppressWarnings("optional-interface-property")
    headers?: string[]
    // @SuppressWarnings("optional-interface-property")
    timeout?: number
    // @SuppressWarnings("optional-interface-property")
    connectTimeout?: number
    // @SuppressWarnings("optional-interface-property")
    followRedirects?: boolean
    // @SuppressWarnings("optional-interface-property")
    maxRedirects?: number
    // @SuppressWarnings("optional-interface-property")
    proxy?: string
    // @SuppressWarnings("optional-interface-property")
    proxyAuth?: string
    // @SuppressWarnings("optional-interface-property")
    progressCallback?: (dltotal: number, dlnow: number, ultotal: number, ulnow: number) => int
    // @SuppressWarnings("optional-interface-property")
    maxRetries?: number
}
/**
 * Upload source for request bodies.
 */
export interface UploadSource {
    read(buffer: DataBuffer, offset: int): int
    size(): int
    close(): void
}

/**
 * String-based HTTP response.
 */
export interface HttpResponse {
    reader: StringReader
    getStatusCode(): Promise<int>
}

/**
 * Binary HTTP response wrapper with BinaryReader for reading binary data.
 */
export interface BinaryHttpResponse {
    reader: BinaryReader
    getStatusCode(): Promise<int>
}

/**
  * WebSocket stream interface for bi-directional communication.
  * Provides byte-oriented read/write interface for WebSocket streams.
  */
export interface WebSocketStreamInterface extends ByteStream {
    read(buffer: DataBuffer, offset: int): Promise<int>
    write(buffer: DataBuffer, offset: int, count: int): Promise<int>
    writeText(buffer: DataBuffer, offset: int, count: int): Promise<int>
    close(): Promise<void>
}

/**
 * HttpClient error codes.
 */
export enum HttpClientErrorCode {
    /** Unknown error */
    UNKNOWN = 0,
    /** Network connection failed */
    CONNECTION_FAILED = 1,
    /** Host resolution failed */
    HOST_RESOLUTION_FAILED = 2,
    /** Proxy resolution failed */
    PROXY_RESOLUTION_FAILED = 3,
    /** Proxy connection failed */
    PROXY_CONNECTION_FAILED = 4,
    /** SSL/TLS error */
    SSL_ERROR = 5,
    /** Request timeout */
    TIMEOUT = 6,
    /** HTTP error response (4xx, 5xx) */
    HTTP_ERROR = 7,
    /** Protocol error */
    PROTOCOL_ERROR = 8,
    /** Invalid URL */
    URL_MALFORMED = 9,
    /** Authentication failed */
    AUTHENTICATION_FAILED = 10,
    /** Operation cancelled */
    CANCELLED = 11,
}

/**
 * HttpClient error class.
 */
export class HttpClientError extends Error {
    errorCode: HttpClientErrorCode
    constructor(message: string, errorCode: HttpClientErrorCode) {
        super(message)
        this.errorCode = errorCode
    }
}
