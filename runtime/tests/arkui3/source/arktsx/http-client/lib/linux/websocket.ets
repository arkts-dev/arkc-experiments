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

import { DirectBuffer, DataBuffer } from 'arktsx.io'
import { Libc } from 'arktsx.libc'
import { Curl, CurlEasy, CurlCode, CurlMCode, CurlInfo, CurlOption, CurlWS } from 'arktsx.curl'
import { WebSocketStreamInterface } from '../common'
import { HttpClient, Constants } from './client'
import { CurlCompletionHandler, RawSocketHandler } from './types'

/**
 * WebSocket stream using libcurl's native WebSocket API.
 *
 * Uses CONNECT_ONLY=2 so curl handles HTTP upgrade, frame encoding/decoding,
 * masking, fragmentation, and ping/pong automatically.
 *
 * Connection is async: the easy handle is added to the HttpClient's curl_multi
 * via addCurlHandle(), and the handshake completes via the completion handler
 * callback in the multi event loop — same pattern as HttpStream.
 */
export class WebSocketStream implements WebSocketStreamInterface, RawSocketHandler, CurlCompletionHandler {
    private static readonly debug: boolean = false
    private client: HttpClient
    private curl: CurlEasy
    private socketFd: int = -1
    private connected: boolean = false
    private closed: boolean = false
    private addedToMulti: boolean = false
    private mutex: Mutex = new Mutex()

    // Connect promise resolution — onCurlComplete sets connectError and resolves,
    // connect() checks connectError after await.
    private connectResolve: ((value: void) => void) | undefined = undefined
    private connectError: Error | undefined = undefined

    // Internal DirectBuffers for native I/O
    private recvBuffer: DirectBuffer = new DirectBuffer(65536)
    private sendBuffer: DirectBuffer = new DirectBuffer(135000)

    // Frame metadata: [flags:i32, len:i32, bytesleft_lo:i32, bytesleft_hi:i32, offset_lo:i32, offset_hi:i32]
    private metaBuffer: DirectBuffer = new DirectBuffer(24)

    // Pending payload from partial wsRecv
    private pendingBuffer: DirectBuffer = new DirectBuffer(262144)
    private pendingOffset: int = 0
    private pendingSize: int = 0

    // Read promise — resolved by onSocketReadable when data is available
    private readResolve: (() => void) | undefined = undefined

    constructor(client: HttpClient) {
        super()
        this.client = client
        this.curl = CurlEasy.init()
    }

    async connect(url: string, protocols?: string[], headers?: string[]): Promise<void> {
        this.mutex.lock()
        try {
            if (WebSocketStream.debug) console.log("WebSocket: connecting to " + url)
            if (this.connected || this.closed) {
                throw new Error("WebSocket already used")
            }

            let res = this.curl.setopt_int64(CurlOption.CONNECT_ONLY, 2)
            if (res !== CurlCode.CURLE_OK) {
                throw new Error(`Failed to set CONNECT_ONLY=2: ${res}`)
            }

            this.curl.setopt_int64(CurlOption.TCP_NODELAY, 1)
            this.curl.setopt_int64(CurlOption.TCP_KEEPALIVE, 1)
            this.curl.setopt_int64(CurlOption.TCP_KEEPIDLE, 60)
            this.curl.setopt_int64(CurlOption.TCP_KEEPINTVL, 30)
            this.curl.setopt_int64(CurlOption.CONNECTTIMEOUT, 5)
            if (WebSocketStream.debug) {
                this.curl.setopt_int64(CurlOption.SSL_VERIFYPEER, 0)
                this.curl.setopt_int64(CurlOption.SSL_VERIFYHOST, 0)
            }

            res = this.curl.setopt_string(CurlOption.URL, url)
            if (res !== CurlCode.CURLE_OK) {
                throw new Error(`Failed to set URL: ${res}`)
            }

            if (protocols && protocols.length > 0) {
                const allHeaders: string[] = []
                allHeaders.push(`Sec-WebSocket-Protocol: ${protocols.join(", ")}`)
                if (headers) {
                    allHeaders.push(...headers)
                }
                this.curl.setopt_headers(allHeaders)
            } else if (headers && headers.length > 0) {
                this.curl.setopt_headers(headers)
            }

            // Register completion handler to get notified when handshake finishes
            this.client.registerCompletionHandler(this.curl, this)

            // Add to multi handle — the dispatcher's event loop will drive the
            // DNS→connect→handshake asynchronously via curl_multi_perform/poll.
            this.addedToMulti = true
        } catch (e) {
            console.error(`[WebSocket] Connection setup failed: ${e}`)
            throw e
        } finally {
            this.mutex.unlock()
        }

        // Await the completion callback from the multi event loop
        await new Promise<void>((resolve, reject) => {
            this.mutex.lock()
            try {
                // Already completed synchronously? (shouldn't happen but be safe)
                if (this.connected) {
                    resolve(undefined as void)
                    return
                }
                if (this.closed) {
                    this.connectError = new Error("WebSocket closed before connect completed")
                    resolve(undefined as void)
                    return
                }
                this.connectResolve = () => resolve(undefined as void)
            } finally {
                this.mutex.unlock()
            }

            // Now add the handle outside mutex to avoid deadlock with multiPoll
            const rc = this.client.addCurlHandle(this.curl)
            if (rc !== CurlMCode.CURLM_OK) {
                this.mutex.lock()
                try {
                    this.connectResolve = undefined
                    this.connectError = new Error(`Failed to add WebSocket handle to multi: ${rc}`)
                    // Roll back the registration performed before addCurlHandle so we
                    // don't leak a completion-handler entry / stale addedToMulti flag.
                    this.addedToMulti = false
                    this.client.unregisterCompletionHandler(this.curl)
                } finally {
                    this.mutex.unlock()
                }
                resolve(undefined as void)
            }
        })

        // Check if connect succeeded or failed
        if (this.connectError !== undefined) {
            const err = this.connectError as Error
            this.connectError = undefined
            throw err
        }
    }

    // --- CurlCompletionHandler ---

    onCurlComplete(result: int, error?: Error): void {
        this.mutex.lock()
        let resolveFunc: ((value: void) => void) | undefined = undefined
        try {
            if (result !== CurlCode.CURLE_OK) {
                const errMsg = error !== undefined ? error.message : `WebSocket connection failed: ${result}`
                console.error(`[WebSocket] Connection failed: ${errMsg}`)
                this.closed = true
                this.connectError = new Error(`WebSocket connection failed: ${result}`)
                resolveFunc = this.connectResolve
                this.connectResolve = undefined
            } else {
                // Handshake succeeded — extract socket fd
                try {
                    const sockfd = this.curl.getinfo_long(CurlInfo.ACTIVESOCKET).toInt()
                    if (sockfd <= 0) {
                        throw new Error("No active socket after WebSocket handshake")
                    }
                    this.socketFd = sockfd
                    if (WebSocketStream.debug) console.error(`[WS] Connected, socketFd=${sockfd}`)

                    // Register with HttpClient for raw socket events
                    this.client.registerRawSocket(this.socketFd, this)
                    this.connected = true
                    resolveFunc = this.connectResolve
                    this.connectResolve = undefined
                } catch (e) {
                    const msg = e instanceof Error ? (e as Error).message : String(e)
                    console.error(`[WebSocket] Post-handshake error: ${msg}`)
                    this.closed = true
                    this.connectError = new Error(`WebSocket handshake error: ${msg}`)
                    resolveFunc = this.connectResolve
                    this.connectResolve = undefined
                }
            }
        } finally {
            this.mutex.unlock()
        }
        // Resolve outside mutex — connect() will check connectError
        if (resolveFunc !== undefined) {
            resolveFunc!(undefined as void)
        }
    }

    async read(buffer: DataBuffer, offset: int): Promise<int> {
        this.mutex.lock()
        try {
            if (this.socketFd <= 0 || this.closed) {
                throw new Error("Not connected")
            }

            // Serve pending payload first
            if (this.pendingSize > 0) {
                const capacity = buffer.length() - offset
                const toCopy = Math.min(this.pendingSize, capacity).toInt()
                buffer.copyFrom(this.pendingBuffer, this.pendingOffset, offset, toCopy)
                this.pendingOffset += toCopy
                this.pendingSize -= toCopy
                if (this.pendingSize === 0) {
                    this.pendingOffset = 0
                }
                if (WebSocketStream.debug) console.log(`[WebSocket] read: served ${toCopy} bytes from pending`)
                return toCopy
            }

            // Try wsRecv — if would block, poll socket fd until readable then retry
            return await this.recvWithPoll(buffer, offset)
        } finally {
            this.mutex.unlock()
        }
    }

    private async recvWithPoll(buffer: DataBuffer, offset: int): Promise<int> {
        const capacity = buffer.length() - offset
        if (capacity <= 0) return 0

        // Try wsRecv in a loop. When it would block (n===0), yield to the
        // event loop and wait for onSocketReadable to signal data is available.
        let attempts = 0
        while (attempts < 1000) {
            const n = this.curl.wsRecv(this.recvBuffer.address(), this.recvBuffer.length(), this.metaBuffer.address())

            if (n > 0) {
                const flags = this.metaBuffer.readInt32(0)
                if (WebSocketStream.debug) {
                    console.log(`[WebSocket] wsRecv returned ${n} bytes, flags=${flags}`)
                }
                if ((flags & CurlWS.CLOSE) !== 0) {
                    throw new Error("Close frame received")
                }

                // Control frames: never surface to the caller. Answer PING with a
                // PONG carrying the same payload so the peer doesn't time us out.
                if ((flags & CurlWS.PING) !== 0) {
                    try {
                        if (n > this.sendBuffer.length()) {
                            this.sendBuffer.close()
                            this.sendBuffer = new DirectBuffer(n)
                        }
                        this.sendBuffer.copyFrom(this.recvBuffer, 0, 0, n)
                        this.curl.wsSend(this.sendBuffer.address(), n, 0, CurlWS.PONG)
                    } catch (e) {
                        if (WebSocketStream.debug) console.log(`[WebSocket] PONG send failed: ${e}`)
                    }
                    continue
                }
                if ((flags & CurlWS.PONG) !== 0) {
                    continue
                }

                const toCopy = Math.min(n, capacity).toInt()
                buffer.copyFrom(this.recvBuffer, 0, offset, toCopy)

                if (n > toCopy) {
                    const leftover = n - toCopy
                    if (this.pendingBuffer.length() < leftover) {
                        this.pendingBuffer.close()
                        this.pendingBuffer = new DirectBuffer(leftover)
                    }
                    this.pendingBuffer.copyFrom(this.recvBuffer, toCopy, 0, leftover)
                    this.pendingOffset = 0
                    this.pendingSize = leftover
                }
                return toCopy
            }

            if (n < 0) {
                const code = 0 - n
                if (code === CurlCode.CURLE_RECV_ERROR) {
                    throw new Error("Connection closed")
                }
                throw new Error(`wsRecv failed: ${code} (${Curl.strerror(code)})`)
            }

            // n === 0: would block. Suspend until onSocketReadable fires. That only
            // fires on POLLIN (client.ets multiPoll), and curl_ws_recv drains the
            // socket each call — so we resume on genuinely new data, not a spin.
            if (this.closed) {
                throw new Error("Connection closed")
            }
            this.mutex.unlock()
            try {
                await this.waitForReadable()
            } finally {
                this.mutex.lock()
            }
            if (this.closed) {
                throw new Error("Connection closed")
            }
            attempts++
        }
        throw new Error("recvWithPoll: too many attempts")
    }

    /**
     * Wait for data to become available on the socket.
     * Instead of blocking with Libc.poll(), we yield to the event loop.
     * The socket fd is registered as a raw socket with HttpClient's multiPoll,
     * so onSocketReadable() will fire when data arrives.
     */
    private async waitForReadable(): Promise<void> {
        await new Promise<void>((resolve, reject) => {
            this.mutex.lock()
            try {
                this.readResolve = () => resolve(undefined as void)
            } finally {
                this.mutex.unlock()
            }
            // Wake the dispatcher so it checks our raw socket fd
            this.client.wakeup()
        })
    }

    async write(buffer: DataBuffer, offset: int, count: int): Promise<int> {
        this.mutex.lock()
        try {
            if (this.socketFd <= 0 || this.closed) {
                throw new Error("Not connected")
            }
            const available = buffer.length() - offset
            if (available <= 0 || count <= 0) return 0
            const length = Math.min(count, available).toInt()

            if (length > this.sendBuffer.length()) {
                this.sendBuffer.close()
                this.sendBuffer = new DirectBuffer(length)
            }
            this.sendBuffer.copyFrom(buffer, offset, 0, length)

            return await this.sendWithPoll(length, CurlWS.BINARY)
        } finally {
            this.mutex.unlock()
        }
    }

    async writeText(buffer: DataBuffer, offset: int, count: int): Promise<int> {
        this.mutex.lock()
        try {
            if (this.socketFd <= 0 || this.closed) {
                throw new Error("Not connected")
            }
            const available = buffer.length() - offset
            if (available <= 0 || count <= 0) return 0
            const length = Math.min(count, available).toInt()

            if (length > this.sendBuffer.length()) {
                this.sendBuffer.close()
                this.sendBuffer = new DirectBuffer(length)
            }
            this.sendBuffer.copyFrom(buffer, offset, 0, length)

            return await this.sendWithPoll(length, CurlWS.TEXT)
        } finally {
            this.mutex.unlock()
        }
    }

    private async sendWithPoll(totalLength: int, frameType: int): Promise<int> {
        let sent = 0
        let attempts = 0
        while (sent < totalLength && attempts < 1000) {
            const remaining = totalLength - sent
            const n = this.curl.wsSend(this.sendBuffer.address() + sent, remaining, 0, frameType)
            if (WebSocketStream.debug) console.log(`[WebSocket] sendWithPoll: wsSend returned ${n}, sent=${sent}/${totalLength}`)

            if (n > 0) {
                sent += n
                continue
            }

            if (n < 0) {
                const code = 0 - n
                if (code === CurlCode.CURLE_AGAIN) {
                    // Would block — yield and retry
                } else {
                    throw new Error(`wsSend failed: ${code} (${Curl.strerror(code)})`)
                }
            }
            // n === 0 or CURLE_AGAIN: yield to event loop, wait briefly
            this.mutex.unlock()
            try {
                await this.waitForWritable()
            } finally {
                this.mutex.lock()
            }
            if (this.closed) throw new Error("Connection closed")
            attempts++
        }
        if (sent === 0) throw new Error("sendWithPoll: failed to send any data")
        return sent
    }

    /** Yield to event loop for a brief moment when send would block */
    private async waitForWritable(): Promise<void> {
        // Wake the dispatcher to drive the event loop, then wait for onSocketReadable
        // (which fires for both read and write readiness on raw sockets)
        await this.waitForReadable()
    }

    async close(): Promise<void> {
        this.mutex.lock()
        try {
            if (this.closed) return
            if (this.connected) {
                try {
                    this.curl.wsSend(this.sendBuffer.address(), 0, 0, CurlWS.CLOSE)
                } catch (e) {
                    if (WebSocketStream.debug) console.log(`[WebSocket] close frame error (ignored): ${e}`)
                }
            }
            this.closed = true
            this.connected = false

            // Reject any pending connect promise
            if (this.connectResolve !== undefined) {
                this.connectError = new Error("WebSocket closed")
                const resolve = this.connectResolve
                this.connectResolve = undefined
                this.mutex.unlock()
                try {
                    resolve!(undefined as void)
                } catch (e) {
                    // ignore
                }
                this.mutex.lock()
            }

            if (this.socketFd > 0) {
                this.client.unregisterRawSocket(this.socketFd)
                this.socketFd = -1
            }

            // Remove from the multi and free the easy handle on the dispatcher
            // worker (remove before close) so it never races curl_multi_perform.
            // disposeCurlHandle owns the close in that case; only close directly
            // here when the handle never reached the multi.
            if (this.addedToMulti) {
                this.addedToMulti = false
                this.mutex.unlock()
                try {
                    this.client.unregisterCompletionHandler(this.curl)
                    this.client.disposeCurlHandle(this.curl)
                } catch (e) {
                    if (WebSocketStream.debug) console.log(`[WebSocket] multi cleanup error (ignored): ${e}`)
                }
                this.mutex.lock()
            } else {
                try {
                    this.curl.peer.close()
                } catch (e) {
                    if (WebSocketStream.debug) console.log(`[WebSocket] curl cleanup error (ignored): ${e}`)
                }
            }

            this.recvBuffer.close()
            this.sendBuffer.close()
            this.metaBuffer.close()
            this.pendingBuffer.close()
            this.pendingOffset = 0
            this.pendingSize = 0
        } finally {
            this.mutex.unlock()
        }
    }

    // --- RawSocketHandler (kept for HttpClient integration, also used as fallback) ---

    onSocketReadable(): void {
        // Called by HttpClient's event loop when socket has data.
        // Resolve any pending waitForReadable() promise.
        this.mutex.lock()
        const resolve = this.readResolve
        this.readResolve = undefined
        this.mutex.unlock()
        if (resolve !== undefined) {
            (resolve as (v: void) => void)(undefined as void)
        }
    }

    onSocketWritable(): void {}

    onSocketError(): void {
        let resolve: ((v: void) => void) | undefined = undefined
        this.mutex.lock()
        try {
            if (this.closed) return
            this.closed = true
            this.connected = false
            resolve = this.readResolve
            this.readResolve = undefined
            if (this.socketFd > 0) {
                this.client.unregisterRawSocket(this.socketFd)
                this.socketFd = -1
            }
        } finally {
            this.mutex.unlock()
        }
        if (resolve !== undefined) {
            (resolve as (v: void) => void)(undefined as void)
        }
    }

    getInterest(): int {
        return Constants.POLLIN | Constants.POLLERR | Constants.POLLHUP
    }
}
