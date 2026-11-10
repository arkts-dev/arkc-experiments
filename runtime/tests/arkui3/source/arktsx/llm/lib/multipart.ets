/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

import { DataBuffer, DirectBuffer } from 'arktsx.io'
import { UploadSource, encodeStringToDataBuffer, createUploadSource } from 'arktsx.http-client'

const MULTIPART_BOUNDARY = "arktsx-llm-multipart-boundary"

/**
 * Escapes a value destined for a multipart header line. Strip CR/LF (header-line
 * injection) and backslash-escape quotes so a caller-controlled name/filename
 * cannot break out of the Content-Disposition/Content-Type header.
 */
function sanitizeHeaderValue(value: string): string {
    let result = ""
    for (let i = 0; i < value.length; i++) {
        const ch = value.substring(i, i + 1)
        if (ch === "\"") {
            result += "\\\""
        } else if (ch !== "\r" && ch !== "\n") {
            result += ch
        }
    }
    return result
}

export class MultipartField {
    name: string = ""
    value: string = ""
}

export class MultipartFile {
    name: string = ""
    filename: string = ""
    contentType: string = ""
    data: DataBuffer | undefined = undefined
}

export class MultipartFormData {
    readonly source: UploadSource
    readonly contentType: string

    constructor(source: UploadSource, contentType: string) {
        this.source = source
        this.contentType = contentType
    }
}

/**
 * Builds a multipart/form-data body from ordered text fields and one binary file
 * field. The returned UploadSource owns the combined buffer; the caller's file
 * buffer is copied, not consumed, and remains owned by the caller.
 */
export function buildMultipartFormData(fields: MultipartField[], file: MultipartFile): MultipartFormData {
    const boundary = MULTIPART_BOUNDARY
    const segments: DataBuffer[] = []
    const owned: boolean[] = []
    let total = 0

    const pushString = (text: string): void => {
        const buffer = encodeStringToDataBuffer(text)
        segments.push(buffer)
        owned.push(true)
        total += buffer.length()
    }

    for (let i = 0; i < fields.length; i++) {
        pushString(`--${boundary}\r\nContent-Disposition: form-data; name="${sanitizeHeaderValue(fields[i].name)}"\r\n\r\n${fields[i].value}\r\n`)
    }
    pushString(`--${boundary}\r\nContent-Disposition: form-data; name="${sanitizeHeaderValue(file.name)}"; filename="${sanitizeHeaderValue(file.filename)}"\r\nContent-Type: ${sanitizeHeaderValue(file.contentType)}\r\n\r\n`)
    const audio = file.data
    if (audio !== undefined) {
        segments.push(audio)
        owned.push(false)
        total += audio.length()
    }
    pushString(`\r\n--${boundary}--\r\n`)

    const combined = new DirectBuffer(total)
    let offset = 0
    for (let i = 0; i < segments.length; i++) {
        combined.copyFrom(segments[i], 0, offset, segments[i].length())
        offset += segments[i].length()
        if (owned[i]) {
            segments[i].close()
        }
    }
    return new MultipartFormData(createUploadSource(combined), `multipart/form-data; boundary=${boundary}`)
}
