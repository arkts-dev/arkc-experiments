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

import { CoroutineExtras } from "arkruntime/debug";

import {
    DeserializerBase,
    KSerializerBuffer,
    pointer,
    nullptr,
    disposeCallback,
} from "@koalaui/interop"
import {
    Curl,
    CurlCode,
    CurlEasy,
    CurlInfo,
    CurlMCode,
    CurlMsg,
    CurlMsgType,
    CurlMulti,
    CurlOption,
    createProgressCallback,
    createReadCallback,
    createHeaderCallback,
} from "arktsx.curl"
import { Libc } from "arktsx.libc"
import { OutI32 } from "arktsx.utils"
import {
    ByteStream,
    DataBuffer,
    DirectBuffer,
    Dispatcher,
    DispatcherOwner,
    DispatcherWaiter,
    WaitResult,
    WakeupHub,
    StringReader,
} from "arktsx.io"
import {
    BinaryHttpResponse,
    BinaryReader,
    HttpClientError,
    HttpClientErrorCode,
    HttpClientInterface,
    HttpResponse,
    HttpStreamInterface,
    RequestOptions,
    StringUploadSource,
    UploadSource,
} from '../common'
import {
    CurlCompletionHandler,
    RawSocketHandler,
} from './types'
import {
    WebSocketStream,
} from './websocket'


export class Constants {
   static POLLIN: int = 1
   static POLLPRI: int = 2
   static POLLOUT: int = 4
   static POLLERR: int = 8
   static POLLHUP: int = 16
}

class U {
    static min(x1: int, x2: int): int {
        return x1 < x2 ? x1 : x2
    }
    static min3(x1: int, x2: int, x3: int): int {
        return U.min(x1, U.min(x2, x3))
    }
    static max(x1: int, x2: int): int {
        return x1 > x2 ? x1 : x2
    }

    static mergeHeaders(defaultHeaders: string[], headers: string[] | undefined): string[] {
        const headerMap = new Map<string, string>();
        for (const header of defaultHeaders) {
            const idx = header.indexOf(':');
            if (idx > 0) {
                headerMap.set(header.substring(0, idx).trim().toLowerCase(), header);
            }
        }
        if (headers !== undefined) {
            for (const header of headers) {
                const idx = header.indexOf(':');
                if (idx > 0) {
                    headerMap.set(header.substring(0, idx).trim().toLowerCase(), header);
                }
            }
        }
        return Array.from(headerMap.values());
    }

    static mapCurlError(curlCode: int): HttpClientErrorCode {
        if (HttpClient.debug) console.log(`mapCurlError: curlCode=${curlCode}, strerror=${Curl.strerror(curlCode)}`)
        switch (curlCode) {
            case CurlCode.CURLE_COULDNT_RESOLVE_PROXY.valueOf():
                return HttpClientErrorCode.PROXY_RESOLUTION_FAILED
            case CurlCode.CURLE_COULDNT_RESOLVE_HOST.valueOf():
                return HttpClientErrorCode.HOST_RESOLUTION_FAILED
            case CurlCode.CURLE_COULDNT_CONNECT.valueOf():
                return HttpClientErrorCode.CONNECTION_FAILED
            case CurlCode.CURLE_OPERATION_TIMEDOUT.valueOf():
                return HttpClientErrorCode.TIMEOUT
            case CurlCode.CURLE_SSL_CONNECT_ERROR.valueOf():
            case CurlCode.CURLE_SSL_CERTPROBLEM.valueOf():
            case CurlCode.CURLE_SSL_CIPHER.valueOf():
            case CurlCode.CURLE_PEER_FAILED_VERIFICATION.valueOf():
            case CurlCode.CURLE_SSL_ENGINE_NOTFOUND.valueOf():
            case CurlCode.CURLE_SSL_ENGINE_SETFAILED.valueOf():
            case CurlCode.CURLE_SSL_ENGINE_INITFAILED.valueOf():
            case CurlCode.CURLE_SSL_CACERT_BADFILE.valueOf():
            case CurlCode.CURLE_SSL_CRL_BADFILE.valueOf():
            case CurlCode.CURLE_SSL_ISSUER_ERROR.valueOf():
            case CurlCode.CURLE_SSL_PINNEDPUBKEYNOTMATCH.valueOf():
            case CurlCode.CURLE_SSL_INVALIDCERTSTATUS.valueOf():
            case CurlCode.CURLE_SSL_CLIENTCERT.valueOf():
                return HttpClientErrorCode.SSL_ERROR
            case CurlCode.CURLE_URL_MALFORMAT.valueOf():
                return HttpClientErrorCode.URL_MALFORMED
            case CurlCode.CURLE_REMOTE_ACCESS_DENIED.valueOf():
            case CurlCode.CURLE_LOGIN_DENIED.valueOf():
            case CurlCode.CURLE_AUTH_ERROR.valueOf():
                return HttpClientErrorCode.AUTHENTICATION_FAILED
            case CurlCode.CURLE_HTTP_RETURNED_ERROR.valueOf():
                return HttpClientErrorCode.HTTP_ERROR
            case CurlCode.CURLE_ABORTED_BY_CALLBACK.valueOf():
                return HttpClientErrorCode.CANCELLED
            case CurlCode.CURLE_UNSUPPORTED_PROTOCOL.valueOf():
            case CurlCode.CURLE_WEIRD_SERVER_REPLY.valueOf():
            case CurlCode.CURLE_FTP_WEIRD_PASS_REPLY.valueOf():
            case CurlCode.CURLE_FTP_WEIRD_PASV_REPLY.valueOf():
            case CurlCode.CURLE_FTP_WEIRD_227_FORMAT.valueOf():
            case CurlCode.CURLE_FTP_ACCEPT_FAILED.valueOf():
            case CurlCode.CURLE_FTP_PORT_FAILED.valueOf():
            case CurlCode.CURLE_FTP_COULDNT_USE_REST.valueOf():
            case CurlCode.CURLE_RANGE_ERROR.valueOf():
            case CurlCode.CURLE_HTTP_POST_ERROR.valueOf():
            case CurlCode.CURLE_QUOTE_ERROR.valueOf():
            case CurlCode.CURLE_WRITE_ERROR.valueOf():
            case CurlCode.CURLE_READ_ERROR.valueOf():
            case CurlCode.CURLE_SEND_ERROR.valueOf():
            case CurlCode.CURLE_RECV_ERROR.valueOf():
            case CurlCode.CURLE_CHUNK_FAILED.valueOf():
            case CurlCode.CURLE_HTTP2_STREAM.valueOf():
            case CurlCode.CURLE_HTTP3.valueOf():
            case CurlCode.CURLE_QUIC_CONNECT_ERROR.valueOf():
            case CurlCode.CURLE_PROXY.valueOf():
                return HttpClientErrorCode.PROTOCOL_ERROR
            default:
                return HttpClientErrorCode.UNKNOWN
        }
    }
}

class IOChunk {
    ioBuffer: DirectBuffer
    offset: int = 0
    length: int
    next: IOChunk | undefined = undefined

    constructor(src: pointer, length: int) {
        // Allocate new buffer and copy data to own it
        this.ioBuffer = new DirectBuffer(length)
        if (length > 0 && src != nullptr) {
            Libc.memoryCopy(this.ioBuffer.address(), length, src, length)
        }
        this.length = length
    }

    // Returns how many bytes were consumed from this chunk
    consumeToBuffer(buffer: DataBuffer, bufferOffset: int, maxBytes: int): int {
        // Validate inputs
        if (maxBytes <= 0) {
            return 0
        }
        // Ensure bufferOffset is within valid range [0, buffer.length())
        if (bufferOffset < 0) {
            bufferOffset = 0
        }
        // Ensure chunk offset is within valid range [0, this.length)
        if (this.offset < 0) {
            this.offset = 0
        }
        if (this.offset >= this.length) {
            return 0
        }
        // Calculate available space in buffer (guaranteed non-negative)
        const bufferAvailable = buffer.length() - bufferOffset
        // Calculate available data in chunk (guaranteed non-negative)
        const chunkAvailable = this.length - this.offset
        // Maximum bytes we can copy
        const bytesToCopy = U.min3(bufferAvailable, chunkAvailable, maxBytes)
        // Final safety clamp (should never be negative with above checks)
        const clampedBytes = U.max(0, bytesToCopy)
        if (clampedBytes > 0) {
            buffer.copyFrom(
                this.ioBuffer,
                this.offset,
                bufferOffset,
                clampedBytes
            )
            this.offset += clampedBytes
        }
        return clampedBytes
    }

    isEmpty(): boolean {
        return this.offset >= this.length
    }

    close(): void {
        this.ioBuffer.close()
    }
}

interface ReadResolution {
    resolve: ((value: int) => void) | undefined
    reject: ((error: Error) => void) | undefined
}

interface ConsumeResult {
    bytesConsumed: int
    // @SuppressWarnings("optional-interface-property")
    readResolution?: ReadResolution
    // @SuppressWarnings("optional-interface-property")
    resolutionValue?: int
    // @SuppressWarnings("optional-interface-property")
    resolutionError?: Error
}

export class HttpStream implements ByteStream, HttpStreamInterface {
    private client: HttpClient
    private method: string
    private curl: CurlEasy
    private resolve: ((read: int) => void) | undefined = undefined
    private reject: ((error: Error) => void) | undefined = undefined
    private buffer: DataBuffer | undefined = undefined
    private offset: int = 0
    private initialOffset: int = 0
    private callbackId: int = -1
    private progressCallbackId: int = -1
    private readCallbackId: int = -1
    private headerCallbackId: int = -1
    private uploadSource: UploadSource | undefined = undefined
    private addedToMulti: boolean = false
    private pendingChunksHead: IOChunk | undefined = undefined
    private pendingChunksTail: IOChunk | undefined = undefined
    private totalPendingBytes: int = 0
    private eof: boolean = false
    private statusCode: int = 0
    private statusCodeResolve: ((code: int) => void) | undefined = undefined
    private statusCodeReject: ((error: Error) => void) | undefined = undefined
    private statusCodePromise: Promise<int> | undefined = undefined
    private closing: boolean = false
    private cancelled: boolean = false
    // Note, that mutex is NOT recursive.
    private mutex: Mutex = new Mutex()
    private url: string = ""
    private options: RequestOptions | undefined = undefined
    private maxRetries: int = 0
    private retries: int = 0
    private dataReceived: boolean = false

    private appendChunk(src: pointer, length: int): void {
        const chunk = new IOChunk(src, length)
        this.totalPendingBytes += length

        if (!this.pendingChunksHead) {
            this.pendingChunksHead = chunk
            this.pendingChunksTail = chunk
        } else {
            this.pendingChunksTail!.next = chunk
            this.pendingChunksTail = chunk
        }
    }

    private consumeFromPendingChunks(buffer: DataBuffer, bufferOffset: int, maxBytes: int): int {
        if (maxBytes <= 0) {
            return 0
        }
        // Ensure bufferOffset is within valid range
        if (bufferOffset < 0) {
            bufferOffset = 0
        }
        // Calculate maximum bytes we can write (remaining buffer space)
        const bufferAvailable = buffer.length() - bufferOffset
        if (bufferAvailable <= 0) {
            return 0
        }
        // maxBytes should not exceed bufferAvailable
        const maxCopy = U.min(maxBytes, bufferAvailable)

        let totalCopied = 0
        while (this.pendingChunksHead !== undefined && totalCopied < maxCopy) {
            const chunk = this.pendingChunksHead!
            const bytesLeft = maxCopy - totalCopied
            // Calculate effective offset for this chunk
            const effectiveOffset = bufferOffset + totalCopied
            // Ensure effectiveOffset is within bounds (should be, but double-check)
            if (effectiveOffset < 0 || effectiveOffset >= buffer.length()) {
                break
            }
            const copied = chunk.consumeToBuffer(buffer, effectiveOffset, bytesLeft)
            // copied should be non-negative after fixes
            if (copied <= 0) {
                // 0 means no more data can be copied (chunk empty or buffer full)
                break
            }
            totalCopied += copied
            this.totalPendingBytes -= copied
            // Ensure totalPendingBytes doesn't go negative
            if (this.totalPendingBytes < 0) {
                this.totalPendingBytes = 0
            }

            if (chunk.isEmpty()) {
                const nextChunk = chunk.next
                chunk.close()
                this.pendingChunksHead = nextChunk
                if (!this.pendingChunksHead) {
                    this.pendingChunksTail = undefined
                }
            } else {
                // Chunk still has data, stop consuming
                break
            }
        }
        return totalCopied
    }

    private hasPendingChunks(): boolean {
        return this.pendingChunksHead !== undefined
    }

    // Captures read resolution functions and clears fields, returns ReadResolution
    // Caller must hold mutex
    private captureReadResolution(totalBytes: int): ReadResolution {
        if (totalBytes == 0 && !this.eof) {
            throw new Error("Impossible, only return 0 on EOF")
        }
        const resolve = this.resolve
        const reject = this.reject
        this.resolve = undefined
        this.reject = undefined
        this.buffer = undefined
        this.offset = 0
        this.initialOffset = 0
        return { resolve, reject }
    }

    // Returns ConsumeResult with readResolution to call after unlocking mutex
    private tryConsumePendingChunks(): ConsumeResult {
        const buffer = this.buffer
        if (!buffer || !this.hasPendingChunks()) {
            return { bytesConsumed: 0 }
        }
        // Ensure offset is valid
        if (this.offset < 0) {
            if (HttpClient.debug) console.error(`Warning: invalid offset ${this.offset}, resetting to 0`)
            this.offset = 0
        }
        const remaining = buffer.length() - this.offset
        if (remaining <= 0) {
            return { bytesConsumed: 0 }
        }
        const bytesConsumed = this.consumeFromPendingChunks(buffer, this.offset, remaining)
        this.offset += bytesConsumed

        if (bytesConsumed > 0) {
            // Data was consumed into buffer, capture read resolution
            const totalCopied = this.offset - this.initialOffset
            const readResolution = this.captureReadResolution(totalCopied)
            return { bytesConsumed, readResolution, resolutionValue: totalCopied }
        }
        return { bytesConsumed }
    }

    constructor(url: string, client: HttpClient, method: string = "GET", options?: RequestOptions) {
        super()
        this.client = client
        this.method = method
        this.url = url
        this.options = options
        this.maxRetries = (options?.maxRetries ?? 0).toInt()
        this.curl = CurlEasy.init()
        this.initCurl()
    }

    private initCurl(): void {
        // Map curl easy pointer to this stream for completion handling
        this.client.storeStream(this.curl.ptr, this)

        // Set URL
        this.curl.setopt_string(CurlOption.URL, this.url)
        if (HttpClient.debug) console.error(`[HTTP] Creating request: ${this.method} ${this.url}`)

        // Set HTTP method
        if (this.method === "POST") {
            // Enable POST method
            this.curl.setopt_int64(CurlOption.POST, 1)
        } else if (this.method !== "GET") {
            // Use custom request method
            this.curl.setopt_string(CurlOption.CUSTOMREQUEST, this.method)
        }

        // Extract options
        const body = this.options?.body
        const headers = this.options?.headers
        const timeout = this.options?.timeout ?? 0
        const connectTimeout = this.options?.connectTimeout ?? 0
        const followRedirects = this.options?.followRedirects ?? true
        const maxRedirects = this.options?.maxRedirects
        const progressCallback = this.options?.progressCallback
        const proxy = this.options?.proxy
        const proxyAuth = this.options?.proxyAuth

        // Handle request body (string or UploadSource)
        if (body !== undefined) {
            if (body instanceof string) {
                // String body: set as POSTFIELDS for POST, or use read callback for other methods
                if (this.method === "POST") {
                    this.curl.setopt_string(CurlOption.POSTFIELDS, body)
                } else {
                    // For non-POST methods with string body, create UploadSource wrapper
                    this.uploadSource = new StringUploadSource(body)
                }
            } else {
                // UploadSource
                this.uploadSource = body
                // Set up read callback after progress callback setup
            }
        }

        // Merge default headers with user headers (user headers override defaults)
        const defaultHeaders = [
            "User-Agent: Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
            "Accept: text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,image/apng,*/*;q=0.8,application/signed-exchange;v=b3;q=0.7",
            "Accept-Language: en-US,en;q=0.9"
        ];

        const mergedHeaders = U.mergeHeaders(defaultHeaders, headers);

        // Set headers
        const setHeadersResult = this.curl.setopt_headers(mergedHeaders);
        if (setHeadersResult !== CurlCode.CURLE_OK) {
            if (HttpClient.debug) console.error(`Failed to set headers: ${Curl.strerror(setHeadersResult)} (${setHeadersResult})`);
        }
        // Enable verbose logging for debugging
        if (HttpClient.debug) this.curl.setopt_int64(CurlOption.VERBOSE, 1)

        // Set timeout options (curl expects seconds, we receive milliseconds)
        if (timeout > 0) {
            const timeoutSeconds = Math.max(1, Math.ceil(timeout / 1000))
            this.curl.setopt_int64(CurlOption.TIMEOUT, timeoutSeconds.toLong())
            if (HttpClient.debug) console.log(`Set TIMEOUT to ${timeoutSeconds} seconds (from ${timeout} ms)`)
        }
        if (connectTimeout > 0) {
            const connectTimeoutSeconds = Math.max(1, Math.ceil(connectTimeout / 1000))
            this.curl.setopt_int64(CurlOption.CONNECTTIMEOUT, connectTimeoutSeconds.toLong())
            if (HttpClient.debug) console.log(`Set CONNECTTIMEOUT to ${connectTimeoutSeconds} seconds (from ${connectTimeout} ms)`)
        }

        // Set proxy options
        if (proxy !== undefined) {
            if (HttpClient.debug) console.log(`Setting proxy: ${proxy}`)
            const result = this.curl.setopt_string(CurlOption.PROXY, proxy)
            if (HttpClient.debug) console.log(`Proxy setopt result: ${result} (${Curl.strerror(result)})`)
            if (result !== CurlCode.CURLE_OK) {
                if (HttpClient.debug) console.error(`Failed to set proxy: ${Curl.strerror(result)} (${result})`)
            } else {
                // Enable verbose logging to see proxy connection attempts
                if (HttpClient.debug) this.curl.setopt_int64(CurlOption.VERBOSE, 1)
                // Set proxy type to HTTP (default is 0, but explicit)
                this.curl.setopt_int64(CurlOption.PROXYTYPE, 0)
                // Set NOPROXY to empty string to prevent fallback to direct connection
                const noProxyResult = this.curl.setopt_string(CurlOption.NOPROXY, "")
                if (noProxyResult !== CurlCode.CURLE_OK) {
                    if (HttpClient.debug) console.error(`Failed to set NOPROXY: ${Curl.strerror(noProxyResult)} (${noProxyResult})`)
                }

                // Set proxy-specific timeouts
                if (connectTimeout > 0) {
                    const proxyConnectTimeoutSeconds = Math.max(1, Math.ceil(connectTimeout / 1000))
                    const proxyConnectResult = this.curl.setopt_int64(CurlOption.PROXY_CONNECTTIMEOUT, proxyConnectTimeoutSeconds.toLong())
                    if (proxyConnectResult !== CurlCode.CURLE_OK) {
                        if (HttpClient.debug) console.error(`Failed to set PROXY_CONNECTTIMEOUT: ${Curl.strerror(proxyConnectResult)} (${proxyConnectResult})`)
                    } else {
                        if (HttpClient.debug) console.log(`Set PROXY_CONNECTTIMEOUT to ${proxyConnectTimeoutSeconds} seconds`)
                    }
                }
                if (timeout > 0) {
                    const proxyTimeoutSeconds = Math.max(1, Math.ceil(timeout / 1000))
                    const proxyTimeoutResult = this.curl.setopt_int64(CurlOption.PROXYTIMEOUT, proxyTimeoutSeconds.toLong())
                    if (proxyTimeoutResult !== CurlCode.CURLE_OK) {
                        if (HttpClient.debug) console.error(`Failed to set PROXYTIMEOUT: ${Curl.strerror(proxyTimeoutResult)} (${proxyTimeoutResult})`)
                    } else {
                        if (HttpClient.debug) console.log(`Set PROXYTIMEOUT to ${proxyTimeoutSeconds} seconds`)
                    }
                }
            }
        }
        if (proxyAuth !== undefined) {
            const result = this.curl.setopt_string(CurlOption.PROXYUSERPWD, proxyAuth)
            if (result !== CurlCode.CURLE_OK) {
                if (HttpClient.debug) console.error(`Failed to set proxy auth: ${Curl.strerror(result)} (${result})`)
            }
        }

        // Set redirect options
        this.curl.setopt_int64(CurlOption.FOLLOWLOCATION, followRedirects ? 1 : 0)
        if (followRedirects && maxRedirects !== undefined && maxRedirects >= 0) {
            this.curl.setopt_int64(CurlOption.MAXREDIRS, maxRedirects.toLong())
        }

        // Set progress callback if provided
        if (progressCallback !== undefined) {
            HttpClient.callbackMutex.lock()
            let progressCallbackId = -1
            try {
                progressCallbackId = createProgressCallback(progressCallback)
            } finally {
                HttpClient.callbackMutex.unlock()
            }
            let progressCallbackSetupFailed = false

            // Enable progress meter
            const setNoProgressResult = this.curl.setopt_int64(CurlOption.NOPROGRESS, 0)
            if (setNoProgressResult !== CurlCode.CURLE_OK) {
                if (HttpClient.debug) console.error(`Failed to enable progress meter: ${Curl.strerror(setNoProgressResult)} (${setNoProgressResult})`)
                progressCallbackSetupFailed = true
            }

            // Set progress callback if meter enabled successfully
            if (!progressCallbackSetupFailed) {
                const setCallbackResult = this.curl.setopt_callback(CurlOption.PROGRESSFUNCTION, progressCallbackId)
                if (setCallbackResult !== CurlCode.CURLE_OK) {
                    if (HttpClient.debug) console.error(`Failed to set progress callback: ${Curl.strerror(setCallbackResult)} (${setCallbackResult})`)
                    // Try to disable progress meter we just enabled
                    try {
                        this.curl.setopt_int64(CurlOption.NOPROGRESS, 1)
                    } catch (e) {
                        // Ignore
                    }
                    progressCallbackSetupFailed = true
                }
            }

            if (progressCallbackSetupFailed) {
                // Clean up callback since setup failed
                HttpClient.callbackMutex.lock()
                try {
                    disposeCallback(progressCallbackId)
                } finally {
                    HttpClient.callbackMutex.unlock()
                }
                // this.progressCallbackId remains -1 (no callback)
            } else {
                // All succeeded, store the ID
                this.progressCallbackId = progressCallbackId
            }
        }

        // Register write callback with dispatcher
        this.callbackId = this.client.registerWriteCallback(
            (data: KSerializerBuffer, length: int): int => this.onWriteCallback(data, length)
        )

        // Set write callback in curl
        this.curl.set_write_function_data(this.callbackId)

        // Set up header callback to capture HTTP status code
        HttpClient.callbackMutex.lock()
        let headerCallbackId = -1
        try {
            headerCallbackId = createHeaderCallback(
                (header: string, totalSize: number): int => this.onHeaderCallback(header, totalSize)
            )
        } finally {
            HttpClient.callbackMutex.unlock()
        }
        const setHeaderResult = this.curl.setopt_callback(CurlOption.HEADERFUNCTION, headerCallbackId)
        if (setHeaderResult !== CurlCode.CURLE_OK) {
            if (HttpClient.debug) console.error(`Failed to set header callback: ${Curl.strerror(setHeaderResult)} (${setHeaderResult})`)
            HttpClient.callbackMutex.lock()
            try {
                disposeCallback(headerCallbackId)
            } finally {
                HttpClient.callbackMutex.unlock()
            }
        } else {
            this.headerCallbackId = headerCallbackId
        }

        // Set up read callback if upload source provided
        // @SuppressWarnings("implicit-truthiness")
        if (this.uploadSource) {
            this.setupReadCallback()
        }
    }

    private setupReadCallback(): void {
        // @SuppressWarnings("implicit-truthiness")
        if (!this.uploadSource) {
            return
        }
        const size = this.uploadSource!.size()

        // Configure based on HTTP method
        if (this.method === "POST") {
            // POST with read callback
            if (size >= 0) {
                this.curl.setopt_int64(CurlOption.POSTFIELDSIZE_LARGE, size.toLong())
            } else {
                // Unknown size, curl will use chunked transfer encoding
                this.curl.setopt_int64(CurlOption.POSTFIELDSIZE_LARGE, -1)
            }
        } else {
            // PUT, PATCH, DELETE, or other custom method with upload
            // Enable upload mode
            this.curl.setopt_int64(CurlOption.UPLOAD, 1)
            if (size >= 0) {
                this.curl.setopt_int64(CurlOption.INFILESIZE_LARGE, size.toLong())
            } else {
                // Unknown size, curl will use chunked transfer encoding
                this.curl.setopt_int64(CurlOption.INFILESIZE_LARGE, -1)
            }
        }

        // Create read callback
        const readCallback = (bufferPointer: pointer, totalSize: number): int => {
            // Wrap bufferPointer in DirectBuffer for writing
            const targetBuffer = new DirectBuffer(bufferPointer, totalSize.toInt(), undefined)
            const bytesRead = this.uploadSource!.read(targetBuffer, 0)
            if (bytesRead < 0) {
                // Error, abort transfer
                return -1
            }
            return bytesRead
        }
        HttpClient.callbackMutex.lock()
        try {
            this.readCallbackId = createReadCallback(readCallback)
        } finally {
            HttpClient.callbackMutex.unlock()
        }
        this.curl.setopt_callback(CurlOption.READFUNCTION, this.readCallbackId)
    }

    private teardownCurl(): void {
        if (this.addedToMulti) {
            this.addedToMulti = false
            this.client.removeCurlHandle(this.curl)
        }
        if (this.callbackId !== -1) {
            this.client.unregisterWriteCallback(this.callbackId)
            this.callbackId = -1
        }
        const oldPtr = this.curl.ptr
        if (this.progressCallbackId !== -1) {
            HttpClient.callbackMutex.lock()
            try { disposeCallback(this.progressCallbackId) } finally { HttpClient.callbackMutex.unlock() }
            this.progressCallbackId = -1
        }
        if (this.readCallbackId !== -1) {
            HttpClient.callbackMutex.lock()
            try { disposeCallback(this.readCallbackId) } finally { HttpClient.callbackMutex.unlock() }
            this.readCallbackId = -1
        }
        if (this.headerCallbackId !== -1) {
            HttpClient.callbackMutex.lock()
            try { disposeCallback(this.headerCallbackId) } finally { HttpClient.callbackMutex.unlock() }
            this.headerCallbackId = -1
        }
        this.client.removeStream(oldPtr)
        // @SuppressWarnings("implicit-truthiness")
        if (this.uploadSource) {
            try { this.uploadSource!.close() } catch (e) { if (HttpClient.debug) console.error(`Error closing upload source: ${e}`) }
            this.uploadSource = undefined
        }
        this.curl.peer.close()
    }

    private resetForRetry(): void {
        this.teardownCurl()
        this.curl = CurlEasy.init()
        this.eof = false
        this.statusCode = 0
        this.statusCodeResolve = undefined
        this.statusCodeReject = undefined
        this.statusCodePromise = undefined
        console.log(`[HTTP] Retry ${this.retries}/${this.maxRetries}`)
        this.initCurl()
    }

    onWriteCallback(data: KSerializerBuffer, length: int): int {
        this.mutex.lock()
        let readResolution: ReadResolution | undefined = undefined
        let resolutionValue: int | undefined = undefined
        let resolutionError: Error | undefined = undefined
        try {
            // Try to get HTTP status code if not already set
            if (this.statusCode === 0) {
                try {
                    const responseCode = this.curl.getinfo_long(CurlInfo.RESPONSE_CODE)
                    const code = responseCode.toInt()
                    this.resolveStatusCodeUnlocked(code)
                } catch (e) {
                    // Status code not available yet, keep as 0
                }
            }

            const deserializer = new DeserializerBase(data, length)
            const rawData = deserializer.readPointer()
            const rawDataLength = deserializer.readInt32()

            if (rawDataLength > 0) {
                // Always store data in chunk
                this.appendChunk(rawData, rawDataLength)
                this.dataReceived = true

                // Try to consume from pending chunks if we have a buffer
                if (this.buffer) {
                    const result = this.tryConsumePendingChunks()
                    readResolution = result.readResolution
                    resolutionValue = result.resolutionValue
                    resolutionError = result.resolutionError
                    // Return total bytes consumed (rawDataLength) since we stored all data
                    return rawDataLength
                }
                // No buffer yet, but we stored data, so return rawDataLength as consumed
                return rawDataLength
            } else if (rawDataLength === 0) {
                // Zero-length callback can occur before final completion,
                // e.g. during redirect handling. Final EOF is signaled in complete().
                return 0
            }
            return 0
        } finally {
            this.mutex.unlock()
            // @SuppressWarnings("implicit-truthiness")
            if (readResolution) {
                if (resolutionError !== undefined) {
                    readResolution.reject?.(resolutionError)
                } else {
                    readResolution.resolve?.(resolutionValue!)
                }
            }
        }
    }

    private onHeaderCallback(header: string, totalSize: number): int {
        this.mutex.lock()
        try {
            // Parse HTTP status line (e.g., "HTTP/1.1 200 OK\r\n")
            if (header.startsWith("HTTP/")) {
                // Extract status code: after first space, before next space
                const parts = header.split(' ')
                if (parts.length >= 2) {
                    try {
                        const code = parseInt(parts[1])
                        if (!isNaN(code)) {
                            this.resolveStatusCodeUnlocked(code.toInt())
                            if (HttpClient.debug) console.error(`[HTTP] Status code set to ${this.statusCode}`)
                        }
                    } catch (e) {
                        // Ignore parse errors
                    }
                }
            }
            // Return number of bytes processed (totalSize)
            return totalSize.toInt()
        } finally {
            this.mutex.unlock()
        }
    }

    async close(): Promise<void> {
        // Prevent reentrancy and multiple close calls
        if (this.closing) {
            return Promise.resolve()
        }
        this.closing = true

        let needRemoveCurlHandle = false
        let curlPtr: pointer = 0
        let writeCallbackId = -1
        let progressCallbackId = -1
        let readCallbackId = -1
        let headerCallbackId = -1
        let uploadSource: UploadSource | undefined = undefined

        this.mutex.lock()
        try {
            if (this.addedToMulti) {
                needRemoveCurlHandle = true
                this.addedToMulti = false
            }
            if (this.callbackId !== -1) {
                writeCallbackId = this.callbackId
                this.callbackId = -1
            }
            if (this.progressCallbackId !== -1) {
                progressCallbackId = this.progressCallbackId
                this.progressCallbackId = -1
            }
            if (this.readCallbackId !== -1) {
                readCallbackId = this.readCallbackId
                this.readCallbackId = -1
            }
            if (this.headerCallbackId !== -1) {
                headerCallbackId = this.headerCallbackId
                this.headerCallbackId = -1
            }
            // @SuppressWarnings("implicit-truthiness")
            if (this.uploadSource) {
                uploadSource = this.uploadSource
                this.uploadSource = undefined
            }
            curlPtr = this.curl.ptr

            this.resolve = undefined
            this.reject = undefined
            this.buffer = undefined
            this.initialOffset = 0

            // Clean up pending chunks
            let chunk = this.pendingChunksHead
            while (chunk) {
                const next = chunk.next
                chunk.close()
                chunk = next
            }
            this.pendingChunksHead = undefined
            this.pendingChunksTail = undefined
            this.totalPendingBytes = 0
        } finally {
            this.mutex.unlock()
        }

        // Perform client operations outside mutex to avoid deadlock
        try {
            if (needRemoveCurlHandle) {
                this.client.removeCurlHandle(this.curl)
            }
            if (writeCallbackId !== -1) {
                this.client.unregisterWriteCallback(writeCallbackId)
            }
            if (curlPtr !== 0) {
                this.client.removeStream(curlPtr)
            }
        } catch (error) {
            if (HttpClient.debug) console.error(`Error during HttpStream.close() client operations: ${error}`)
        }

        // Clean up curl callback data (safe after removing from multi)
        try {
            if (writeCallbackId !== -1 && curlPtr !== 0) {
                try {
                    this.curl.set_write_function_data(0)
                } catch (e) {
                    throw e
                }
            }
            if (progressCallbackId !== -1 && curlPtr !== 0) {
                try {
                    this.curl.setopt_callback(CurlOption.PROGRESSFUNCTION, 0)
                } catch (e) {
                    throw e
                }
            }
            if (readCallbackId !== -1 && curlPtr !== 0) {
                try {
                    this.curl.setopt_callback(CurlOption.READFUNCTION, 0)
                } catch (e) {
                    throw e
                }
            }
            if (headerCallbackId !== -1 && curlPtr !== 0) {
                try {
                    this.curl.setopt_callback(CurlOption.HEADERFUNCTION, 0)
                } catch (e) {
                    throw e
                }
            }
        } catch (error) {
            if (HttpClient.debug) console.error(`Error during HttpStream.close() curl cleanup: ${error}`)
            throw error
        }

        // Dispose callbacks (write callback already disposed via unregisterWriteCallback)
        if (progressCallbackId !== -1) {
            try {
                HttpClient.callbackMutex.lock()
                try {
                    disposeCallback(progressCallbackId)
                } finally {
                    HttpClient.callbackMutex.unlock()
                }
            } catch (e) {
                if (HttpClient.debug) console.error(`Failed to dispose progress callback: ${e}`)
            }
        }
        if (readCallbackId !== -1) {
            try {
                HttpClient.callbackMutex.lock()
                try {
                    disposeCallback(readCallbackId)
                } finally {
                    HttpClient.callbackMutex.unlock()
                }
            } catch (e) {
                if (HttpClient.debug) console.error(`Failed to dispose read callback: ${e}`)
            }
        }
        if (headerCallbackId !== -1) {
            try {
                HttpClient.callbackMutex.lock()
                try {
                    disposeCallback(headerCallbackId)
                } finally {
                    HttpClient.callbackMutex.unlock()
                }
            } catch (e) {
                if (HttpClient.debug) console.error(`Failed to dispose header callback: ${e}`)
            }
        }

        // Close upload source
        // @SuppressWarnings("implicit-truthiness")
        if (uploadSource) {
            try {
                uploadSource.close()
            } catch (error) {
                if (HttpClient.debug) console.error(`Error closing upload source: ${error}`)
            }
        }

        this.cleanup()

        return Promise.resolve()
    }

    async write(buffer: DataBuffer, offset: int, count: int): Promise<int> {
        throw new Error(`Unsupported`)
    }

    async read(buffer: DataBuffer, offset: int): Promise<int> {
        while (true) {
            try {
                const result = await this.doRead(buffer, offset)
                if (result > 0) {
                    this.dataReceived = true
                }
                return result
            } catch (e) {
                const httpError = e instanceof HttpClientError ? e : undefined
                const errorCode = httpError?.errorCode
                const isRetryable = errorCode !== undefined
                    && (errorCode === HttpClientErrorCode.TIMEOUT
                        || errorCode === HttpClientErrorCode.CONNECTION_FAILED
                        || errorCode === HttpClientErrorCode.HOST_RESOLUTION_FAILED)
                if (!this.dataReceived && isRetryable && this.retries < this.maxRetries) {
                    this.retries++
                    this.resetForRetry()
                    continue
                }
                throw e
            }
        }
    }

    private async doRead(buffer: DataBuffer, offset: int): Promise<int> {
        this.mutex.lock()
        let readResolution: ReadResolution | undefined = undefined
        let resolutionValue: int | undefined = undefined
        let resolutionError: Error | undefined = undefined
        try {
            if (this.reject || this.resolve) {
                throw new Error("Already in read")
            }

            return new Promise<int>((resolve, reject) => {
                this.resolve = resolve
                this.reject = reject
                this.buffer = buffer
                this.offset = offset
                this.initialOffset = offset

                // First, try to consume any pending chunks
                const result = this.tryConsumePendingChunks()
                readResolution = result.readResolution
                resolutionValue = result.resolutionValue
                resolutionError = result.resolutionError
                // If read was resolved by tryConsumePendingChunks, return early
                if (!this.resolve) {
                    return
                }

                // If EOF reached, no more data will arrive
                if (this.eof) {
                    const totalCopied = this.offset - this.initialOffset
                    const resolution = this.captureReadResolution(totalCopied)
                    readResolution = resolution
                    resolutionValue = totalCopied
                    return
                }

                // Add to multi handle if not already added
                try {
                    this.ensureStarted()
                } catch (error) {
                    // Capture resolution for error case
                    const resolution = this.captureReadResolution(0)
                    readResolution = resolution
                    resolutionError = error
                    return
                }

                // Note: The transfer will be started by multiPoll() in the dispatcher
                // The write callback will be invoked when data arrives
            })
        } finally {
            this.mutex.unlock()
            // @SuppressWarnings("implicit-truthiness")
            if (readResolution) {
                if (resolutionError !== undefined) {
                    readResolution!.reject?.(resolutionError!)
                } else {
                    readResolution!.resolve?.(resolutionValue!)
                }
            }
        }
    }

    // Called when transfer completes (success or error)
    complete(result: int, error?: Error): void {
        this.mutex.lock()
        let readResolution: ReadResolution | undefined = undefined
        let resolutionValue: int | undefined = undefined
        let resolutionError: Error | undefined = undefined
        try {
            // Transfer is complete, mark EOF
            this.eof = true

            if (error) {
                readResolution = this.captureReadResolution(0)
                resolutionError = error
                this.rejectStatusCodeUnlocked(error)
            } else {
                // Get HTTP status code if request succeeded
                try {
                    const responseCode = this.curl.getinfo_long(CurlInfo.RESPONSE_CODE)
                    const code = responseCode.toInt()
                    // Only update status code if not already set
                    if (this.statusCode === 0) {
                        this.resolveStatusCodeUnlocked(code)
                    }
                } catch (e) {
                    if (HttpClient.debug) console.error("Failed to get HTTP status code:", e)
                    // Don't overwrite existing status code
                    if (this.statusCode === 0) {
                        this.resolveStatusCodeUnlocked(0)
                    }
                }

                if (this.resolve) {
                    // Transfer succeeded, resolve pending read with bytes read so far
                    const totalBytes = this.offset - this.initialOffset
                    readResolution = this.captureReadResolution(totalBytes)
                    resolutionValue = totalBytes
                }
            }
            // If no pending read, nothing to do
        } finally {
            this.mutex.unlock()
            // @SuppressWarnings("implicit-truthiness")
            if (readResolution) {
                if (resolutionError !== undefined) {
                    readResolution.reject?.(resolutionError)
                } else {
                    readResolution.resolve?.(resolutionValue!)
                }
            }
        }
    }

    removeFromMulti(): void {
        let needRemove = false
        this.mutex.lock()
        try {
            if (this.addedToMulti) {
                needRemove = true
                this.addedToMulti = false
            }
        } finally {
            this.mutex.unlock()
        }
        if (needRemove) {
            this.client.removeCurlHandle(this.curl)
        }
    }

    private ensureStarted(): void {
        // Caller must hold mutex
        if (!this.addedToMulti && !this.eof && !this.closing && !this.cancelled) {
            // Claim the slot
            this.addedToMulti = true
            // Release mutex while calling client.addCurlHandle to avoid deadlock
            this.mutex.unlock()
            try {
                const rc = this.client.addCurlHandle(this.curl)
                if (rc !== CurlMCode.CURLM_OK) {
                    const error = new Error(`Failed to add handle to multi: ${rc}`)
                    // Re-acquire mutex to update state and reject status code
                    this.mutex.lock()
                    try {
                        this.rejectStatusCodeUnlocked(error)
                        this.addedToMulti = false  // rollback
                    } finally {
                        this.mutex.unlock()
                    }
                    throw error
                }
            } finally {
                // Ensure mutex is re-locked before returning to caller
                this.mutex.lock()
            }
        }
    }

    async getStatusCode(): Promise<int> {
        this.mutex.lock()
        try {
            // If status code already known (non-zero) or stream has ended/errored
            if (this.statusCode !== 0 || this.eof || this.closing || this.cancelled) {
                return this.statusCode
            }
            // Create promise if not already created
            if (this.statusCodePromise === undefined) {
                this.statusCodePromise = new Promise<int>((resolve, reject) => {
                    this.statusCodeResolve = resolve
                    this.statusCodeReject = reject
                })
            }
            // Ensure request is started so we can get a status code
            try {
                this.ensureStarted()
            } catch (error) {
                // ensureStarted already called rejectStatusCode, just rethrow
                throw error
            }
            return this.statusCodePromise!
        } finally {
            this.mutex.unlock()
        }
    }

    private resolveStatusCodeUnlocked(code: int): void {
        this.statusCode = code
        if (this.statusCodeResolve) {
                this.statusCodeResolve!(code)
                this.statusCodeResolve = undefined
                this.statusCodeReject = undefined
                this.statusCodePromise = undefined
        }
    }

    private rejectStatusCodeUnlocked(error: Error): void {
        if (this.statusCodeReject) {
                // Reject existing promise
                this.statusCodeReject!(error)
                this.statusCodeResolve = undefined
                this.statusCodeReject = undefined
                // Keep statusCodePromise as rejected promise for future callers
            } else if (this.statusCodePromise === undefined) {
                // Create a rejected promise for future callers
                this.statusCodePromise = Promise.reject<int>(error)
            }
            // If statusCodePromise already exists but no reject callback,
            // it means promise was already rejected, nothing to do
    }

    private cleanup() {
        if (!this.cancelled)
            this.curl.peer.close()
    }

    cancel(error: Error): void {
        this.mutex.lock()
        try {
            if (this.cancelled) {
                return
            }
            this.cancelled = true
            // Reject any pending read
            if (this.reject) {
                this.reject?.(error)
                this.resolve = undefined
                this.reject = undefined
                this.buffer = undefined
                this.initialOffset = 0
                this.offset = 0
            }
            // Mark as EOF to prevent further reads
            this.eof = true
            // Reject status code promise if pending
            this.rejectStatusCodeUnlocked(error)
        } finally {
            this.mutex.unlock()
        }

        // Capture data for cleanup (outside mutex to avoid deadlock)
        let needUnregisterWriteCallback = false
        let writeCallbackId = -1
        let needRemoveCurlHandle = false
        let progressCallbackId = -1
        let readCallbackId = -1
        let headerCallbackId = -1
        let pendingChunksHead: IOChunk | undefined = undefined
        this.mutex.lock()
        try {
            if (this.callbackId !== -1) {
                needUnregisterWriteCallback = true
                writeCallbackId = this.callbackId
                this.callbackId = -1
            }
            if (this.addedToMulti) {
                needRemoveCurlHandle = true
                this.addedToMulti = false
            }
            if (this.progressCallbackId !== -1) {
                progressCallbackId = this.progressCallbackId
                this.progressCallbackId = -1
            }
            if (this.readCallbackId !== -1) {
                readCallbackId = this.readCallbackId
                this.readCallbackId = -1
            }
            if (this.headerCallbackId !== -1) {
                headerCallbackId = this.headerCallbackId
                this.headerCallbackId = -1
            }
            // Capture pending chunks list and clear it
            pendingChunksHead = this.pendingChunksHead
            this.pendingChunksHead = undefined
            this.pendingChunksTail = undefined
            this.totalPendingBytes = 0
        } finally {
            this.mutex.unlock()
        }

        // Perform client operations outside mutex
        try {
            if (needUnregisterWriteCallback) {
                this.client.unregisterWriteCallback(writeCallbackId)
            }
            if (needRemoveCurlHandle) {
                this.client.removeCurlHandle(this.curl)
            }
        } catch (e) {
            if (HttpClient.debug) console.error(`Error during cancel client operations: ${e}`)
            throw e
        }

        // Clean up curl callback data (safe after removing from multi)
        const curlPtr = this.curl.ptr
        try {
            if (writeCallbackId !== -1 && curlPtr !== 0) {
                try {
                    this.curl.set_write_function_data(0)
                } catch (e) {
                    throw e
                }
            }
            if (progressCallbackId !== -1 && curlPtr !== 0) {
                try {
                    this.curl.setopt_callback(CurlOption.PROGRESSFUNCTION, 0)
                } catch (e) {
                    throw e
                }
            }
            if (readCallbackId !== -1 && curlPtr !== 0) {
                try {
                    this.curl.setopt_callback(CurlOption.READFUNCTION, 0)
                } catch (e) {
                    throw e
                }
            }
            if (headerCallbackId !== -1 && curlPtr !== 0) {
                try {
                    this.curl.setopt_callback(CurlOption.HEADERFUNCTION, 0)
                } catch (e) {
                    throw e
                }
            }
        } catch (e) {
            if (HttpClient.debug) console.error(`Error during cancel curl cleanup: ${e}`)
            throw e
        }

        // Dispose callbacks
        if (writeCallbackId !== -1 && !needUnregisterWriteCallback) {
            try {
                HttpClient.callbackMutex.lock()
                try {
                    disposeCallback(writeCallbackId)
                } finally {
                    HttpClient.callbackMutex.unlock()
                }
            } catch (e) {
                if (HttpClient.debug) console.error(`Failed to dispose write callback: ${e}`)
            }
        }
        if (progressCallbackId !== -1) {
            try {
                HttpClient.callbackMutex.lock()
                try {
                    disposeCallback(progressCallbackId)
                } finally {
                    HttpClient.callbackMutex.unlock()
                }
            } catch (e) {
                if (HttpClient.debug) console.error(`Failed to dispose progress callback: ${e}`)
            }
        }
        if (readCallbackId !== -1) {
            try {
                HttpClient.callbackMutex.lock()
                try {
                    disposeCallback(readCallbackId)
                } finally {
                    HttpClient.callbackMutex.unlock()
                }
            } catch (e) {
                if (HttpClient.debug) console.error(`Failed to dispose read callback: ${e}`)
            }
        }
        if (headerCallbackId !== -1) {
            try {
                HttpClient.callbackMutex.lock()
                try {
                    disposeCallback(headerCallbackId)
                } finally {
                    HttpClient.callbackMutex.unlock()
                }
            } catch (e) {
                if (HttpClient.debug) console.error(`Failed to dispose header callback: ${e}`)
            }
        }

        // Clean up pending chunks
        let chunk = pendingChunksHead
        while (chunk) {
            const next = chunk.next
            chunk.close()
            chunk = next
        }

        // Clean up curl easy handle (must be after all curl operations)
        this.cleanup()
    }
}

class PollWaiter implements DispatcherWaiter {
    client: HttpClient
    private woken: boolean = false
    constructor(client: HttpClient) {
        this.client = client
    }
    wait(timeout_ms: int): WaitResult {
        if (HttpClient.debug) console.error(`[POLL-WAITER] wait() on worker ${CoroutineExtras.getWorkerId()} timeout=${timeout_ms}`)
        return this.client.multiPoll(timeout_ms)
    }

    wakeup(): void {
        try {
            this.client.wakeup()
        } catch (e) {
            if (HttpClient.debug) console.error(`[HTTP] waiter wakeup error: ${e}`)
            throw e
        }
    }

    cleanup(): void {}

    markWoken(value: boolean): void {
        this.woken = value
    }

    isWoken(): boolean {
        return this.woken
    }
}

export class HttpClient implements DispatcherOwner, HttpClientInterface {
    static {
        Curl.global_init(0)
    }

    public static readonly debug: boolean = false
    public static readonly callbackMutex: Mutex = new Mutex()

    private dispatcher: Dispatcher
    curl: CurlMulti
    private streams = new Map<pointer, HttpStream>()
    private completionHandlers = new Map<pointer, CurlCompletionHandler>()
    private cancelled = false
    private mutex: Mutex = new Mutex()
    private pendingHandles: CurlEasy[] = []
    private pendingDisposals: CurlEasy[] = []
    private addedHandles: Set<pointer> = new Set<pointer>()
    private isCancelled(): boolean {
        this.mutex.lock()
        try {
            return this.cancelled
        } finally {
            this.mutex.unlock()
        }
    }

    constructor(hub?: WakeupHub) {
        this.curl = CurlMulti.init()
        this.dispatcher = new Dispatcher(new PollWaiter(this), this, hub)
    }

    wakeup(): void {
        this.curl.wakeup()
    }

    // Public interface for HttpStream to use without exposing internal fields
    registerWriteCallback(callback: (data: KSerializerBuffer, length: int) => int): int {
        HttpClient.callbackMutex.lock()
        try {
            return this.dispatcher.register(callback)
        } finally {
            HttpClient.callbackMutex.unlock()
        }
    }

    unregisterWriteCallback(callbackId: int): void {
        HttpClient.callbackMutex.lock()
        try {
            this.dispatcher.unregister(callbackId)
        } finally {
            HttpClient.callbackMutex.unlock()
        }
    }

    registerReadCallback(callback: (data: KSerializerBuffer, length: int) => int): int {
        HttpClient.callbackMutex.lock()
        try {
            return this.dispatcher.register(callback)
        } finally {
            HttpClient.callbackMutex.unlock()
        }
    }

    unregisterReadCallback(callbackId: int): void {
        HttpClient.callbackMutex.lock()
        try {
            this.dispatcher.unregister(callbackId)
        } finally {
            HttpClient.callbackMutex.unlock()
        }
    }

    addCurlHandle(curl: CurlEasy): CurlMCode {
        this.mutex.lock()
        try {
            if (this.cancelled) {
                // Client has been shut down, don't add new handles
                if (HttpClient.debug) console.error(`[HTTP] addCurlHandle: client cancelled, skipping`)
                return CurlMCode.CURLM_OK // Return OK to avoid error propagation
            }
            // Check if handle already added or pending
            if (this.addedHandles.has(curl.ptr)) {
                if (HttpClient.debug) console.error(`[HTTP] addCurlHandle: handle ${curl.ptr} already added, skipping`)
                return CurlMCode.CURLM_OK
            }
            // Check if already in pending queue
            for (const pending of this.pendingHandles) {
                if (pending.ptr === curl.ptr) {
                    if (HttpClient.debug) console.error(`[HTTP] addCurlHandle: handle ${curl.ptr} already pending, skipping`)
                    return CurlMCode.CURLM_OK
                }
            }
            // Add to pending queue, will be processed in multiPoll()
            this.pendingHandles.push(curl)
            if (HttpClient.debug) console.error(`[HTTP] addCurlHandle: queued handle ${curl.ptr}, pending=${this.pendingHandles.length}`)
            return CurlMCode.CURLM_OK
        } finally {
            this.mutex.unlock()
            this.wakeup()
        }
    }

    removeCurlHandle(curl: CurlEasy): void {
        this.mutex.lock()
        try {
            if (this.cancelled) {
                // Client has been shut down, but we still need to remove handle from curl multi
                // to prevent callback invocations after cleanup
                if (HttpClient.debug) console.error(`[HTTP] removeCurlHandle: client cancelled, attempting to remove from curl multi`)
                // Skip queue operations since collections are already cleared
            } else {
                // Remove from pending queue if present
                const pendingIndex = this.pendingHandles.findIndex(h => h.ptr === curl.ptr)
                if (pendingIndex >= 0) {
                    this.pendingHandles.splice(pendingIndex, 1)
                    if (HttpClient.debug) console.error(`[HTTP] removeCurlHandle: removed pending handle ${curl.ptr}, pending=${this.pendingHandles.length}`)
                    return
                }
                // Remove from added handles set
                this.addedHandles.delete(curl.ptr)
            }
            // Actually remove from curl multi (even when cancelled).
            // NOTE: this runs on the caller thread, not the dispatcher worker, so it
            // can race a concurrent curl_multi_perform on the same multi handle.
            // libcurl's multi interface is not thread-safe across these calls; the
            // proper fix is to defer removal to the worker, but that requires the
            // easy handle's lifetime to outlive the deferred removal (the caller
            // currently frees it in cleanup() immediately after this returns).
            try {
                const rc = this.curl.remove_handle(curl)
                if (rc !== CurlMCode.CURLM_OK && HttpClient.debug) {
                    console.error(`[HTTP] removeCurlHandle failed: ${rc}`)
                }
            } catch (e) {
                if (HttpClient.debug) console.error(`[HTTP] removeCurlHandle: curl.remove_handle error: ${e}`)
                // Ignore errors - handle might be invalid
            }
        } finally {
            this.mutex.unlock()
            this.wakeup()
        }
    }

    // Remove a handle from the multi AND free it, both on the dispatcher worker
    // (remove before close), so curl_multi_remove_handle never races the worker's
    // curl_multi_perform. The caller must NOT peer.close() the handle afterwards —
    // ownership transfers here. Safe only for handles whose teardown does nothing
    // else to the handle on the caller thread between this call and the worker's
    // close (e.g. WebSocketStream.close). HttpStream.close resets callbacks after
    // removal, so it cannot use this and still calls removeCurlHandle directly.
    disposeCurlHandle(curl: CurlEasy): void {
        this.mutex.lock()
        let defer = false
        try {
            if (this.cancelled) {
                // Worker stopped (shutdown path); shutdown removes handles itself.
            } else {
                const idx = this.pendingHandles.findIndex(h => h.ptr === curl.ptr)
                if (idx >= 0) {
                    this.pendingHandles.splice(idx, 1)
                    // Was queued but never added to the multi — no removal needed.
                } else if (this.addedHandles.delete(curl.ptr)) {
                    this.pendingDisposals.push(curl)
                    defer = true
                }
            }
        } finally {
            this.mutex.unlock()
        }
        if (defer) {
            this.wakeup()
        } else {
            try { curl.peer.close() } catch (e) { if (HttpClient.debug) console.error(`[HTTP] disposeCurlHandle close: ${e}`) }
        }
    }

    registerCompletionHandler(curl: CurlEasy, handler: CurlCompletionHandler): void {
        this.mutex.lock()
        try {
            this.completionHandlers.set(curl.ptr, handler)
        } finally {
            this.mutex.unlock()
        }
    }

    unregisterCompletionHandler(curl: CurlEasy): void {
        this.mutex.lock()
        try {
            this.completionHandlers.delete(curl.ptr)
        } finally {
            this.mutex.unlock()
        }
    }

    socketAction(sockfd: int, ev_bitmask: int, running_handles: OutI32): CurlMCode {
        return this.curl.socket_action(sockfd, ev_bitmask, running_handles)
    }

    assign(sockfd: int, sockptr: pointer): CurlMCode {
        return this.curl.assign(sockfd, sockptr)
    }

    perform(running_handles: OutI32): CurlMCode {
        return this.curl.perform(running_handles)
    }

    infoRead(msgs_in_queue: OutI32): CurlMsg | undefined {
        return this.curl.info_read(msgs_in_queue)
    }

    storeStream(ptr: pointer, stream: HttpStream): void {
        this.mutex.lock()
        try {
            this.streams.set(ptr, stream)
        } finally {
            this.mutex.unlock()
        }
        this.wakeup()
    }

    getStream(ptr: pointer): HttpStream | undefined {
        this.mutex.lock()
        try {
            return this.streams.get(ptr)
        } finally {
            this.mutex.unlock()
        }
    }

    removeStream(ptr: pointer): void {
        this.mutex.lock()
        try {
            this.streams.delete(ptr)
        } finally {
            this.mutex.unlock()
        }
    }

    onError(error: Error): void {
        if (HttpClient.debug) console.log(`HttpClient dispatcher error: ${error.message} ${error.stack}`)
        // Optionally shutdown the dispatcher to prevent further errors
        this.shutdown()
    }

    shutdown(): void {
        // Declare variables outside try block so they're accessible in finally
        let streamsCopy: HttpStream[] = []
        let handlersCopy: CurlCompletionHandler[] = []
        let rawSocketsCopy: RawSocketHandler[] = []

        // Lock mutex to atomically check/set cancelled and copy collections
        this.mutex.lock()
        try {
            if (this.cancelled) {
                if (HttpClient.debug) console.error(`[HTTP] shutdown: already cancelled, returning`)
                return
            }
            this.cancelled = true
            // Copy collections while holding mutex
            streamsCopy = Array.from(this.streams.values())
            handlersCopy = Array.from(this.completionHandlers.values())
            rawSocketsCopy = Array.from(this.rawSockets.values())

            // Clear collections while still holding mutex
            this.streams.clear()
            this.completionHandlers.clear()
            this.rawSockets.clear()
            this.pendingHandles = []
            this.pendingDisposals = []
            this.addedHandles.clear()
        } finally {
            this.mutex.unlock()
        }

        // Wake up the dispatcher worker if it is blocked inside curl_multi_poll,
        // so it can observe `cancelled` and exit its event loop promptly.
        this.wakeup()

        // Wait for the dispatcher worker to fully exit multiPoll() BEFORE calling
        // dispatcher.shutdown().  This ordering is critical: multiPoll() checks
        // isCancelled() at entry and returns WaitResult.DONE, which causes
        // Dispatcher.run() to exit its event loop naturally.  Calling join() here
        // blocks until the worker observes cancellation and the run() Promise
        // resolves.
        //
        // dispatcher.shutdown() must come AFTER join() because shutdown() calls
        // join(false) internally, which nullifies the internal job handle without
        // waiting.  If shutdown() runs first, the subsequent dispatcher.join()
        // sees job === undefined and returns immediately — the worker may still
        // be inside curl_multi_perform, and the concurrent curl_multi_remove_handle
        // below corrupts the multi's easy-handle list, producing a SIGSEGV on a
        // near-null offset inside curl_multi_perform (the "shutdown should
        // interrupt pending requests" failure).
        this.dispatcher.join()
        this.dispatcher.shutdown()

        // Worker is now stopped -- no thread is inside curl_multi_perform, so it
        // is safe to mutate the multi handle.
        for (const stream of streamsCopy) {
            try {
                stream.removeFromMulti()
            } catch (e) {
                if (HttpClient.debug) console.error(`[HTTP] shutdown: stream.removeFromMulti() error: ${e}`)
                // Ignore errors during shutdown
            }
        }

        // Now safely cancel all streams (disposes callbacks, closes easy handles).
        // No callbacks can be invoked: handles are removed and the dispatcher has exited.
        for (const stream of streamsCopy) {
            const err = new HttpClientError("HttpClient shutdown", HttpClientErrorCode.CANCELLED)
            stream.cancel(err)
        }

        // Cancel all completion handlers
        for (const handler of handlersCopy) {
            const err = new HttpClientError("HttpClient shutdown", HttpClientErrorCode.CANCELLED)
            handler.onCurlComplete(CurlCode.CURLE_ABORTED_BY_CALLBACK, err)
        }

        // Notify raw socket handlers
        for (const handler of rawSocketsCopy) {
            handler.onSocketError()
        }

        // Clean up curl multi handle
        this.curl.peer.close()
    }

    async Get(url: string, options?: RequestOptions): Promise<HttpResponse> {
        return this.request(url, "GET", options)
    }

    async Post(url: string, body: string | UploadSource, options?: RequestOptions): Promise<HttpResponse> {
        const mergedOptions: RequestOptions = {}
        // @SuppressWarnings("implicit-truthiness")
        if (options) {
            if (options.headers !== undefined) mergedOptions.headers = options.headers
            if (options.timeout !== undefined) mergedOptions.timeout = options.timeout
            if (options.connectTimeout !== undefined) mergedOptions.connectTimeout = options.connectTimeout
            if (options.followRedirects !== undefined) mergedOptions.followRedirects = options.followRedirects
            if (options.maxRedirects !== undefined) mergedOptions.maxRedirects = options.maxRedirects
            if (options.progressCallback !== undefined) mergedOptions.progressCallback = options.progressCallback
        }
        mergedOptions.body = body
        return this.request(url, "POST", mergedOptions)
    }

    async request(url: string, method: string = "GET", options?: RequestOptions): Promise<HttpResponse> {
        if (this.isCancelled()) {
            throw new Error("HttpClient has been shutdown")
        }
        const stream = new HttpStream(url, this, method, options)
        const reader = new StringReader(stream)
        return {
            reader,
            getStatusCode: () => stream.getStatusCode()
        } as HttpResponse
    }

    async binaryRequest(url: string, method: string = "GET", options?: RequestOptions): Promise<BinaryHttpResponse> {
        if (this.isCancelled()) {
            throw new Error("HttpClient has been shutdown")
        }
        const stream = new HttpStream(url, this, method, options)
        const reader = new BinaryReader(stream)
        return {
            reader,
            getStatusCode: () => stream.getStatusCode()
        } as BinaryHttpResponse
    }

    async GetBinary(url: string, options?: RequestOptions): Promise<BinaryHttpResponse> {
        return this.binaryRequest(url, "GET", options)
    }

    async PostBinary(url: string, body: string | UploadSource, options?: RequestOptions): Promise<BinaryHttpResponse> {
        const mergedOptions: RequestOptions = {}
        // @SuppressWarnings("implicit-truthiness")
        if (options) {
            if (options.headers !== undefined) mergedOptions.headers = options.headers
            if (options.timeout !== undefined) mergedOptions.timeout = options.timeout
            if (options.connectTimeout !== undefined) mergedOptions.connectTimeout = options.connectTimeout
            if (options.followRedirects !== undefined) mergedOptions.followRedirects = options.followRedirects
            if (options.maxRedirects !== undefined) mergedOptions.maxRedirects = options.maxRedirects
            if (options.progressCallback !== undefined) mergedOptions.progressCallback = options.progressCallback
        }
        mergedOptions.body = body
        return this.binaryRequest(url, "POST", mergedOptions)
    }

    async Put(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<HttpResponse> {
        const mergedOptions: RequestOptions = {}
        // @SuppressWarnings("implicit-truthiness")
        if (options) {
            if (options.headers !== undefined) mergedOptions.headers = options.headers
            if (options.timeout !== undefined) mergedOptions.timeout = options.timeout
            if (options.connectTimeout !== undefined) mergedOptions.connectTimeout = options.connectTimeout
            if (options.followRedirects !== undefined) mergedOptions.followRedirects = options.followRedirects
            if (options.maxRedirects !== undefined) mergedOptions.maxRedirects = options.maxRedirects
            if (options.progressCallback !== undefined) mergedOptions.progressCallback = options.progressCallback
            // Note: body from options will be overwritten by explicit body parameter below
        }
        if (body !== undefined) mergedOptions.body = body
        return this.request(url, "PUT", mergedOptions)
    }

    async PutBinary(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<BinaryHttpResponse> {
        const mergedOptions: RequestOptions = {}
        // @SuppressWarnings("implicit-truthiness")
        if (options) {
            if (options.headers !== undefined) mergedOptions.headers = options.headers
            if (options.timeout !== undefined) mergedOptions.timeout = options.timeout
            if (options.connectTimeout !== undefined) mergedOptions.connectTimeout = options.connectTimeout
            if (options.followRedirects !== undefined) mergedOptions.followRedirects = options.followRedirects
            if (options.maxRedirects !== undefined) mergedOptions.maxRedirects = options.maxRedirects
            if (options.progressCallback !== undefined) mergedOptions.progressCallback = options.progressCallback
        }
        if (body !== undefined) mergedOptions.body = body
        return this.binaryRequest(url, "PUT", mergedOptions)
    }

    async Patch(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<HttpResponse> {
        const mergedOptions: RequestOptions = {}
        // @SuppressWarnings("implicit-truthiness")
        if (options) {
            if (options.headers !== undefined) mergedOptions.headers = options.headers
            if (options.timeout !== undefined) mergedOptions.timeout = options.timeout
            if (options.connectTimeout !== undefined) mergedOptions.connectTimeout = options.connectTimeout
            if (options.followRedirects !== undefined) mergedOptions.followRedirects = options.followRedirects
            if (options.maxRedirects !== undefined) mergedOptions.maxRedirects = options.maxRedirects
            if (options.progressCallback !== undefined) mergedOptions.progressCallback = options.progressCallback
        }
        if (body !== undefined) mergedOptions.body = body
        return this.request(url, "PATCH", mergedOptions)
    }

    async PatchBinary(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<BinaryHttpResponse> {
        const mergedOptions: RequestOptions = {}
        // @SuppressWarnings("implicit-truthiness")
        if (options) {
            if (options.headers !== undefined) mergedOptions.headers = options.headers
            if (options.timeout !== undefined) mergedOptions.timeout = options.timeout
            if (options.connectTimeout !== undefined) mergedOptions.connectTimeout = options.connectTimeout
            if (options.followRedirects !== undefined) mergedOptions.followRedirects = options.followRedirects
            if (options.maxRedirects !== undefined) mergedOptions.maxRedirects = options.maxRedirects
            if (options.progressCallback !== undefined) mergedOptions.progressCallback = options.progressCallback
        }
        if (body !== undefined) mergedOptions.body = body
        return this.binaryRequest(url, "PATCH", mergedOptions)
    }

    async Delete(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<HttpResponse> {
        const mergedOptions: RequestOptions = {}
        // @SuppressWarnings("implicit-truthiness")
        if (options) {
            if (options.headers !== undefined) mergedOptions.headers = options.headers
            if (options.timeout !== undefined) mergedOptions.timeout = options.timeout
            if (options.connectTimeout !== undefined) mergedOptions.connectTimeout = options.connectTimeout
            if (options.followRedirects !== undefined) mergedOptions.followRedirects = options.followRedirects
            if (options.maxRedirects !== undefined) mergedOptions.maxRedirects = options.maxRedirects
            if (options.progressCallback !== undefined) mergedOptions.progressCallback = options.progressCallback
        }
        if (body !== undefined) mergedOptions.body = body
        return this.request(url, "DELETE", mergedOptions)
    }

    async DeleteBinary(url: string, body?: string | UploadSource, options?: RequestOptions): Promise<BinaryHttpResponse> {
        const mergedOptions: RequestOptions = {}
        // @SuppressWarnings("implicit-truthiness")
        if (options) {
            if (options.headers !== undefined) mergedOptions.headers = options.headers
            if (options.timeout !== undefined) mergedOptions.timeout = options.timeout
            if (options.connectTimeout !== undefined) mergedOptions.connectTimeout = options.connectTimeout
            if (options.followRedirects !== undefined) mergedOptions.followRedirects = options.followRedirects
            if (options.maxRedirects !== undefined) mergedOptions.maxRedirects = options.maxRedirects
            if (options.progressCallback !== undefined) mergedOptions.progressCallback = options.progressCallback
        }
        if (body !== undefined) mergedOptions.body = body
        return this.binaryRequest(url, "DELETE", mergedOptions)
    }

    async WebSocket(url: string, protocols?: string[], headers?: string[]): Promise<WebSocketStream> {
        if (this.isCancelled()) {
            throw new Error("HttpClient has been shutdown")
        }
        const ws = new WebSocketStream(this)
        await ws.connect(url, protocols, headers)
        return ws
    }

    // Raw socket support for WebSocket and other bidirectional protocols
    private rawSockets = new Map<int, RawSocketHandler>()


    registerRawSocket(sockfd: int, handler: RawSocketHandler): void {
        this.mutex.lock()
        try {
            this.rawSockets.set(sockfd, handler)
        } finally {
            this.mutex.unlock()
        }
        this.wakeup()
    }

    unregisterRawSocket(sockfd: int): void {
        this.mutex.lock()
        try {
            this.rawSockets.delete(sockfd)
        } finally {
            this.mutex.unlock()
        }
        this.wakeup()
    }

    /**
     * Single iteration of the curl event loop.
     *
     * Canonical curl pattern: add handles → perform (drive state machine) →
     * process completions → poll (wait for socket activity).
     *
     * curl_multi_perform MUST be called before curl_multi_poll so that newly
     * added handles progress through DNS→connect→send before we wait on sockets.
     * Calling poll before perform is the root cause of multi-second delays:
     * poll has no sockets to monitor for new handles and blocks until timeout.
     */
    multiPoll(timeout_ms: int): WaitResult {
        if (this.isCancelled()) {
            if (HttpClient.debug) console.error(`[HTTP] multiPoll() skipped due to cancelled`)
            return WaitResult.DONE
        }

        // --- Phase 1: Add pending handles and drive transfers ---
        // Process pending handles (add to curl multi) BEFORE perform, so the
        // new handles are included in this perform cycle.
        const failedHandles: [CurlEasy, CurlMCode, HttpStream | undefined][] = []
        if (!this.isCancelled()) {
            // Drain deferred disposals on this (worker) thread: remove from the
            // multi, then close — both serialized against perform, which only
            // runs on this thread.
            let toDispose: CurlEasy[] = []
            this.mutex.lock()
            try {
                if (this.pendingDisposals.length > 0) {
                    toDispose = this.pendingDisposals
                    this.pendingDisposals = []
                }
            } finally {
                this.mutex.unlock()
            }
            for (const curl of toDispose) {
                try {
                    const rc = this.curl.remove_handle(curl)
                    if (rc !== CurlMCode.CURLM_OK && HttpClient.debug) console.error(`[HTTP] disposeCurlHandle remove failed: ${rc}`)
                } catch (e) {
                    if (HttpClient.debug) console.error(`[HTTP] disposeCurlHandle remove error: ${e}`)
                }
                try { curl.peer.close() } catch (e) { if (HttpClient.debug) console.error(`[HTTP] disposeCurlHandle close error: ${e}`) }
            }

            this.mutex.lock()
            try {
                while (this.pendingHandles.length > 0) {
                    const curl = this.pendingHandles.shift()!
                    const addRc = this.curl.add_handle(curl)
                    if (addRc !== CurlMCode.CURLM_OK) {
                        const stream = this.streams.get(curl.ptr)
                        this.streams.delete(curl.ptr)
                        this.completionHandlers.delete(curl.ptr)
                        failedHandles.push([curl, addRc, stream])
                        continue
                    }
                    this.addedHandles.add(curl.ptr)
                }
            } finally {
                this.mutex.unlock()
            }
            for (const tuple of failedHandles) {
                const stream = tuple[2]
                if (stream) {
                    stream.complete(0, new HttpClientError(`Failed to add handle to multi: ${tuple[1]}`, HttpClientErrorCode.UNKNOWN))
                }
            }
        }

        // Drive all transfers: DNS → connect → send → receive.
        // For localhost, a single perform() can progress through multiple states
        // because DNS resolves instantly and connect has zero latency.
        if (this.isCancelled()) return WaitResult.DONE
        let runningHandles = new OutI32()
        let rc: CurlMCode
        try {
            rc = this.curl.perform(runningHandles)
        } catch (e) {
            if (HttpClient.debug) console.log(`curl.perform failed: ${e.message}`)
            return WaitResult.DONE
        }
        if (rc !== CurlMCode.CURLM_OK) return WaitResult.DONE

        // Process completed transfers from perform
        if (!this.processMessages()) return WaitResult.DONE

        // --- Phase 2: Wait for socket activity ---
        // Build extra_fds for raw sockets
        let rawSocketCount: int = 0
        let rawSocketEntries: [int, RawSocketHandler][] = []
        this.mutex.lock()
        try {
            rawSocketCount = this.rawSockets.size
            if (rawSocketCount > 0) {
                rawSocketEntries = Array.from(this.rawSockets.entries())
            }
        } finally {
            this.mutex.unlock()
        }
        let extraFdsBuffer: DirectBuffer | undefined = undefined
        if (rawSocketCount > 0) {
            const fdSize = 8
            const buf = new DirectBuffer(rawSocketCount * fdSize)
            extraFdsBuffer = buf
            let offset = 0
            for (const entry of rawSocketEntries) {
                const interest = entry[1].getInterest()
                buf.writeInt32(offset, entry[0])
                buf.writeInt16(offset + 4, interest)
                buf.writeInt16(offset + 6, 0)
                if (HttpClient.debug) console.error(`[HTTP] extra_fd: fd=${entry[0]} interest=${interest}`)
                offset += fdSize
            }
        }
        const ret = new OutI32()
        let pollTimeout: int = 100
        if (this.isCancelled()) {
            pollTimeout = 100
        } else if (timeout_ms >= 0) {
            pollTimeout = timeout_ms
        } else if (runningHandles.get() > 0 || rawSocketCount > 0) {
            pollTimeout = 100
        }

        if (this.isCancelled()) {
            extraFdsBuffer?.close()
            return WaitResult.DONE
        }

        try {
            rc = this.curl.poll(extraFdsBuffer?.address() ?? nullptr, rawSocketCount, pollTimeout, ret)
        } catch (e) {
            if (HttpClient.debug) console.log(`curl.poll failed: ${e.message}`)
            extraFdsBuffer?.close()
            return WaitResult.DONE
        }
        if (this.isCancelled()) {
            extraFdsBuffer?.close()
            return WaitResult.DONE
        }
        if (rc !== CurlMCode.CURLM_OK) {
            extraFdsBuffer?.close()
            return WaitResult.DONE
        }

        // Process raw socket events
        if (extraFdsBuffer !== undefined && rawSocketCount > 0) {
            const reventsMap = new Map<int, int>()
            let offset = 0
            for (let i = 0; i < rawSocketCount; i++) {
                const fd = extraFdsBuffer.readInt32(offset)
                const revents = extraFdsBuffer.readInt16(offset + 6)
                // @SuppressWarnings("implicit-truthiness")
                if (revents && HttpClient.debug) console.error(`[HTTP] raw socket event: fd=${fd} revents=${revents}`)
                reventsMap.set(fd, revents)
                offset += 8
            }
            const validHandlers: [int, RawSocketHandler, int][] = []
            this.mutex.lock()
            try {
                for (const entry of rawSocketEntries) {
                    if (this.rawSockets.get(entry[0]) === entry[1]) {
                        validHandlers.push([entry[0], entry[1], reventsMap.get(entry[0]) ?? 0])
                    }
                }
            } finally {
                this.mutex.unlock()
            }
            for (const tuple of validHandlers) {
                if ((tuple[2] & Constants.POLLIN) != 0) {
                    if (HttpClient.debug) console.error(`[HTTP] calling onSocketReadable fd=${tuple[0]} on worker ${CoroutineExtras.getWorkerId()}`)
                    tuple[1].onSocketReadable()
                }
                if ((tuple[2] & Constants.POLLOUT) != 0) tuple[1].onSocketWritable()
                if ((tuple[2] & (Constants.POLLERR | Constants.POLLHUP)) != 0) tuple[1].onSocketError()
            }
        }
        extraFdsBuffer?.close()

        const numFds = ret.get()
        if (numFds > 0) {
            return WaitResult.WORK
        }
        return WaitResult.TIMEOUT
    }

    private processMessages(): boolean {
        let msgsInQueue = new OutI32()
        while (true) {
            if (this.isCancelled()) {
                break
            }
            let message: CurlMsg | undefined
            try {
                message = this.curl.info_read(msgsInQueue)
            } catch (e) {
                if (HttpClient.debug) console.log(`curl.info_read failed during cleanup: ${e.message}`)
                break
            }
            if (message === undefined) break

            if (message.get_msg() == CurlMsgType.CURLMSG_DONE.valueOf()) {
                const easyHandle = message.get_easy_handle()
                const resultCode = message.get_result()
                // A completion can immediately start a retry on another worker.
                // Detach this transfer before publishing either completion.
                const stream = this.getStream(easyHandle.ptr)
                stream?.removeFromMulti()
                // Notify completion handler if registered
                let handler: CurlCompletionHandler | undefined = undefined
                this.mutex.lock()
                try {
                    handler = this.completionHandlers.get(easyHandle.ptr)
                    // @SuppressWarnings("implicit-truthiness")
                    if (handler) {
                        this.completionHandlers.delete(easyHandle.ptr)
                    }
                } finally {
                    this.mutex.unlock()
                }
                // @SuppressWarnings("implicit-truthiness")
                if (handler) {
                    if (resultCode !== CurlCode.CURLE_OK.valueOf()) {
                        if (HttpClient.debug) console.log(`Request failed with curl error ${resultCode}: ${Curl.strerror(resultCode)}`)
                        const err = new HttpClientError(`HTTP request failed: ${Curl.strerror(resultCode)}`, U.mapCurlError(resultCode))
                        handler.onCurlComplete(resultCode, err)
                    } else {
                        handler.onCurlComplete(resultCode)
                    }
                }
                if (stream) {
                    if (resultCode !== CurlCode.CURLE_OK.valueOf()) {
                        // Transfer failed
                        if (HttpClient.debug) console.log(`Stream request failed with curl error ${resultCode}: ${Curl.strerror(resultCode)}`)
                        const err = new HttpClientError(`HTTP request failed: ${Curl.strerror(resultCode)}`, U.mapCurlError(resultCode))
                        stream.complete(0, err)
                    } else {
                        // Transfer succeeded, complete with 0 bytes (EOF)
                        stream.complete(0)
                    }
                }
            }
            // Check if there are more messages
            if (msgsInQueue.get() === 0) break
        }
        return true
    }

    dumpState(): void {
        this.mutex.lock()
        try {
            console.error(`[HTTP DEBUG] streams=${this.streams.size}, completionHandlers=${this.completionHandlers.size}, rawSockets=${this.rawSockets.size}, cancelled=${this.cancelled}`)
        } finally {
            this.mutex.unlock()
        }
    }

}
