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
 * Codec backend registry — the import gate for heavy decoders
 * (Agentic Toolbox Roadmap: video codecs must stay out of the base
 * module closure so apps that never play video never pay for one).
 *
 * A backend lives in its own package (one nativeModule per package is an
 * .idlizer constraint, and the package boundary *is* the gate): importing
 * it loads its .so, and its register function plugs a session factory in
 * here. The core module ships no codec.
 *
 * Host apps opt in once at entry:
 *   import { registerGav1Backend } from "arktsx.video-codec-gav1"
 *   registerGav1Backend()
 *
 * Missing backends surface as a named state (VideoError.NO_DECODER_BACKEND)
 * that names the codec and the import to add — never as a crash or hang.
 */

import { pointer } from "@koalaui/interop"
import { MediaCodec, mediaCodecToString } from "./types"

/**
 * A live decoder session over one stream. Instances are created and used
 * on the pipeline worker thread only (single-writer discipline).
 */
export interface DecoderSession {
    /** Feed the codec config (IVF sequence header OBU / MP4 av1C). */
    configure(config: pointer, configLength: int, threadCount: int): int
    /** Decode one sample; on FRAME_READY an RGBA frame is in rgbaOut. */
    decode(input: pointer, inputLength: int, rgbaOut: pointer, rgbaCapacityBytes: int): int
    /** Drain frames buffered inside the decoder. */
    flush(rgbaOut: pointer, rgbaCapacityBytes: int): int
    /** Drop pending state and return to idle (pre-seek). */
    flushToIdle(): void
    getWidth(): int
    getHeight(): int
    /** Human-readable text for the last failure ("" when none). */
    getLastErrorText(): string
    /** Release native resources (also called by the finalizer). */
    close(): void
}

/** Creates a DecoderSession bound to freshly-allocated native state. */
export type DecoderSessionFactory = () => DecoderSession

/**
 * Registry state, on static class fields rather than a module-level Map.
 * Registration happens at app entry (typically the main thread) while
 * sessions are created on pipeline worker threads, so every access goes
 * through a Mutex — the real cross-thread contract, not an assumed one.
 */
class DecoderBackendRegistry {
    private static mutex: Mutex = new Mutex()
    private static backends: Map<MediaCodec, DecoderSessionFactory> = new Map<MediaCodec, DecoderSessionFactory>()

    static register(codec: MediaCodec, factory: DecoderSessionFactory): void {
        DecoderBackendRegistry.mutex.lock()
        try {
            DecoderBackendRegistry.backends.set(codec, factory)
        } finally {
            DecoderBackendRegistry.mutex.unlock()
        }
    }

    static factoryFor(codec: MediaCodec): DecoderSessionFactory | undefined {
        DecoderBackendRegistry.mutex.lock()
        try {
            return DecoderBackendRegistry.backends.get(codec)
        } finally {
            DecoderBackendRegistry.mutex.unlock()
        }
    }
}

/**
 * Register a session factory for a codec. Called by backend packages'
 * register functions (e.g. registerGav1Backend) at app entry.
 * A later registration for the same codec replaces the earlier one.
 */
export function registerDecoderBackend(codec: MediaCodec, factory: DecoderSessionFactory): void {
    DecoderBackendRegistry.register(codec, factory)
}

/** True when a backend for the codec is linked and registered. */
export function hasDecoderBackend(codec: MediaCodec): boolean {
    return DecoderBackendRegistry.factoryFor(codec) !== undefined
}

/**
 * Create a decoder session for a codec. Throws when no backend is
 * registered — this is a host-app wiring bug, and the message names the
 * fix. Pipeline code catches it and reports the
 * VideoError.NO_DECODER_BACKEND state instead of crashing.
 */
export function createDecoderSession(codec: MediaCodec): DecoderSession {
    const factory = DecoderBackendRegistry.factoryFor(codec)
    if (factory === undefined) {
        throw new Error(
            `NO_DECODER_BACKEND: no decoder backend registered for '${mediaCodecToString(codec)}' ` +
                `— import the backend package and register it once at app entry, e.g. ` +
                `import { registerGav1Backend } from "arktsx.video-codec-gav1"; registerGav1Backend()`)
    }
    return factory()
}
