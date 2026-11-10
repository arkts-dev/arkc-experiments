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

import { ByteStream, FileStream, ReaderByteStream } from "arktsx.io"
import { OpenFlags } from "arktsx.libc"
import { HttpClient } from "arktsx.http-client"

function ts(): string {
    const d = new Date()
    const h = d.getHours().toString().padStart(2, '0')
    const m = d.getMinutes().toString().padStart(2, '0')
    const s = d.getSeconds().toString().padStart(2, '0')
    const ms = d.getMilliseconds().toString().padStart(3, '0')
    return `${h}:${m}:${s}.${ms}`
}

/**
 * Audio source abstraction. Knows how to open its backing data as a ByteStream.
 */
export interface AudioSource {
    /** Open the source for reading. Returns a ByteStream to read audio data from. */
    open(): Promise<ByteStream>
    /** Human-readable label for logging and debugging. */
    readonly label: string
    /** Whether this source supports efficient seeking (e.g. file-based). */
    readonly seekable: boolean
}

/** Audio source backed by a local file. Seekable. */
class FileAudioSource implements AudioSource {
    private path: string

    constructor(path: string) {
        this.path = path
    }

    get label(): string { return this.path }
    get seekable(): boolean { return true }

    async open(): Promise<ByteStream> {
        return FileStream.open(this.path, OpenFlags.O_RDONLY)
    }
}

/** Audio source backed by an HTTP/HTTPS URL. Not seekable. */
class UrlAudioSource implements AudioSource {
    private url: string
    private http: HttpClient

    constructor(url: string, http: HttpClient) {
        this.url = url
        this.http = http
    }

    get label(): string { return this.url }
    get seekable(): boolean { return false }

    async open(): Promise<ByteStream> {
        console.log(`[AudioSource] ${ts()} GetBinary start: ${this.url}`)
        const t0 = Date.now()
        const response = await this.http.GetBinary(this.url)
        console.log(`[AudioSource] ${ts()} GetBinary returned (${Date.now() - t0}ms)`)
        // Don't await getStatusCode - the transfer already started in binaryRequest().
        // Just start reading directly; errors will surface as empty reads.
        return new ReaderByteStream(response.reader)
    }
}

/** Audio source backed by an arbitrary ByteStream. */
class StreamAudioSource implements AudioSource {
    private stream: ByteStream
    private _label: string
    private _seekable: boolean

    constructor(stream: ByteStream, label?: string, seekable?: boolean) {
        this.stream = stream
        this._label = label ?? "ByteStream"
        this._seekable = seekable ?? false
    }

    get label(): string { return this._label }
    get seekable(): boolean { return this._seekable }

    async open(): Promise<ByteStream> {
        return this.stream
    }
}

export function createFileSource(path: string): AudioSource {
    return new FileAudioSource(path)
}

export function createUrlSource(url: string, http: HttpClient): AudioSource {
    return new UrlAudioSource(url, http)
}

export function createStreamSource(stream: ByteStream, label?: string, seekable?: boolean): AudioSource {
    return new StreamAudioSource(stream, label, seekable)
}
