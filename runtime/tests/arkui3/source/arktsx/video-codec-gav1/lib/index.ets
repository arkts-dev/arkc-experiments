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

/**
 * libgav1 AV1 decoder backend for the video module (Video Stage 1).
 *
 * This package is the import gate: an app that never imports it never loads
 * libVideoCodecGav1NativeModule.so (libgav1 + abseil, statically linked and
 * hidden). Opt in once at app entry:
 *
 *   import { registerGav1Backend } from "arktsx.video-codec-gav1"
 *   registerGav1Backend()
 *
 * After that, createDecoderSession(MediaCodec.AV1) succeeds; without it the
 * pipeline reports VideoError.NO_DECODER_BACKEND naming this import.
 */

import { pointer } from "@koalaui/interop"
import { MediaCodec, registerDecoderBackend, DecoderSession, DecoderSessionFactory } from "arktsx.video"
import { Av1Decoder as NativeAv1Decoder } from "./generated"

/** Adapter from the generated peer to the core registry's session interface. */
class Gav1DecoderSession implements DecoderSession {
    private peer: NativeAv1Decoder

    constructor() {
        this.peer = NativeAv1Decoder.create()
    }

    configure(config: pointer, configLength: int, threadCount: int): int {
        return this.peer.configure(config, configLength, threadCount)
    }

    decode(input: pointer, inputLength: int, rgbaOut: pointer, rgbaCapacityBytes: int): int {
        return this.peer.decode(input, inputLength, rgbaOut, rgbaCapacityBytes)
    }

    flush(rgbaOut: pointer, rgbaCapacityBytes: int): int {
        return this.peer.flush(rgbaOut, rgbaCapacityBytes)
    }

    flushToIdle(): void {
        this.peer.flushToIdle()
    }

    getWidth(): int {
        return this.peer.getWidth()
    }

    getHeight(): int {
        return this.peer.getHeight()
    }

    getLastErrorText(): string {
        return this.peer.getLastErrorText()
    }

    close(): void {
        this.peer.close()
    }
}

/**
 * Register the libgav1 backend for AV1 with the core decoder registry.
 * Call once at application entry. Idempotent.
 */
export function registerGav1Backend(): void {
    const factory: DecoderSessionFactory = (): Gav1DecoderSession => new Gav1DecoderSession()
    registerDecoderBackend(MediaCodec.AV1, factory)
}
