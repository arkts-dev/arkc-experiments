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

// Result type for QR code decoding.

import { Ecc } from "../shared/qrcode-shared"
import { DirectBuffer } from "arktsx.io"

export class DecodedSegment {
    public readonly mode: int            // mode indicator bits
    public readonly text: string         // decoded text (for text modes)
    public readonly bytes: DirectBuffer  // raw bytes (for byte mode)

    public constructor(mode: int, text: string, bytes: DirectBuffer) {
        this.mode = mode
        this.text = text
        this.bytes = bytes
    }
}

export class QrDecoderResult {
    public readonly text: string
    public readonly bytes: DirectBuffer
    public readonly version: int
    public readonly ecl: Ecc
    public readonly maskPattern: int
    public readonly segments: DecodedSegment[]
    public readonly errorsCorrected: int

    public constructor(text: string, bytes: DirectBuffer, version: int, ecl: Ecc,
        maskPattern: int, segments: DecodedSegment[], errorsCorrected: int) {
        this.text = text
        this.bytes = bytes
        this.version = version
        this.ecl = ecl
        this.maskPattern = maskPattern
        this.segments = segments
        this.errorsCorrected = errorsCorrected
    }
}
