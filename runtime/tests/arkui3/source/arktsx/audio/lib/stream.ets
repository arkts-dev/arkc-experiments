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

import { AudioPlayer, Mp3Decoder } from "./generated"
import { ByteStream, DirectBuffer } from "arktsx.io"

/**
 * Play audio from a ByteStream — driven by the audio playback thread:
 *
 * 1. Decode PCM and write to ring buffer
 * 2. await player.needData() — audio callback resolves this when buffer runs low
 * 3. Read from stream, decode more PCM, write to ring buffer
 * 4. Repeat until stream EOF
 */
export async function playStream(stream: ByteStream, label: string): Promise<void> {
    const decoder = Mp3Decoder.create()
    decoder.initStreaming()

    const readBuf = new DirectBuffer(32768)   // 32KB read chunks
    const pcmBuf = new DirectBuffer(8192)     // decode output buffer
    let sampleRate: int = 0
    let channels: int = 0
    let player: AudioPlayer = AudioPlayer.create()
    let streamEof = false

    let totalFrames = 0
    let lastPos = -1.0
    let started = false

    // Pre-feed first chunk so decoder can parse MP3 header
    const firstBytes = await stream.read(readBuf, 0)
    if (firstBytes <= 0) {
        console.log("  No data from stream")
        readBuf.close()
        pcmBuf.close()
        await stream.close()
        return
    }
    decoder.feed(readBuf.address(), firstBytes)

    // Decode + feed loop, paced by audio playback thread
    while (true) {
        // Detect format from MP3 header
        if (sampleRate === 0) {
            sampleRate = decoder.getSampleRate()
            channels = decoder.getChannels()
            if (sampleRate === 0) {
                // Need more data for header
                if (streamEof) break
                const n = await stream.read(readBuf, 0)
                if (n <= 0) {
                    streamEof = true
                    decoder.finishStreaming()
                } else {
                    decoder.feed(readBuf.address(), n)
                }
                continue
            }

            console.log(`  Format: ${sampleRate}Hz, ${channels}ch`)
            const ringSize = sampleRate * channels * 2 * 4
            player.open(sampleRate, channels, ringSize)
        }

        // Decode as much PCM as possible
        const frames = decoder.decode(pcmBuf.address(), pcmBuf.length())

        if (frames <= 0) {
            // Decoder needs more data from the stream
            if (streamEof) break

            const n = await stream.read(readBuf, 0)
            if (n <= 0) {
                streamEof = true
                decoder.finishStreaming()
                // Try one more decode after finish
                const lastFrames = decoder.decode(pcmBuf.address(), pcmBuf.length())
                if (lastFrames <= 0) break
                totalFrames += lastFrames
                const bytes = lastFrames * channels * 2
                if (!started && totalFrames >= sampleRate) {
                    player.play()
                    started = true
                }
                // @SuppressWarnings("unchecked-cast")
                while (player.available() < bytes) await (player.needData() as Promise<undefined>)
                player.write(pcmBuf.address(), bytes)
                break
            }

            decoder.feed(readBuf.address(), n)
            continue
        }

        totalFrames += frames
        const bytes = frames * channels * 2

        // Start playback once we've pre-filled ~1 second
        if (!started && totalFrames >= sampleRate) {
            player.play()
            started = true
        }

        // Wait for ring buffer space — audio callback resolves when it needs more data
        while (player.available() < bytes) {
            // @SuppressWarnings("unchecked-cast")
            await (player.needData() as Promise<undefined>)
        }
        player.write(pcmBuf.address(), bytes)

        const pos = player.getPosition()
        if (pos - lastPos >= 2.0) {
            console.log(`  ${pos.toFixed(1)}s (${label})`)
            lastPos = pos
        }
    }

    // Drain remaining buffered audio
    if (started) {
        if (!player.isPlaying()) player.play()
        console.log(`  Decode complete (${totalFrames} frames). Draining...`)
        // Wait until audio callback has played everything
        while (player.buffered() > 0 && player.isPlaying()) {
            // @SuppressWarnings("unchecked-cast")
            await (player.needData() as Promise<undefined>)
        }
        console.log(`  Finished at ${player.getPosition().toFixed(1)}s`)
    } else {
        console.log("  Failed to decode any audio data")
    }

    player.stop()
    readBuf.close()
    pcmBuf.close()
    await stream.close()
}
