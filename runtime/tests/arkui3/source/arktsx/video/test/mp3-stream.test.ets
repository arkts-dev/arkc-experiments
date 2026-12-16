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

import { Assert } from "@koalaui/harness"
import { DirectBuffer, readFileBinarySync } from "arktsx.io"
import { MediaDemuxer } from "arktsx.video"
import { Mp3Decoder } from "arktsx.audio"
import { SampleStatus, TrackKind, toTrackKind, VideoSampleInfo } from "arktsx.video"

// The engine's audio path: demux MP3 samples from the muxed fixture and feed
// them through Mp3Decoder's streaming mode exactly like runAudioFeed does.
// Pins that streaming decode produces non-silent PCM incrementally (a rewrite
// once decoded zero frames while the video path — clocked by the device's
// silence consumption — kept playing).
const FIXTURE = "test/fixtures/av1-mp3-testsrc.mp4"
const AUDIO_SAMPLE_CAPACITY: int = 32768
const PCM_CAPACITY: int = 8192

export function main(): void {
    const data = readFileBinarySync(FIXTURE)
    const demuxer = MediaDemuxer.create()
    Assert.equal(demuxer.open(data.address(), data.length().toLong()), 0, `open: ${demuxer.getLastError()}`)

    let audioTrack = -1
    const trackCount = demuxer.getTrackCount()
    for (let trackIndex = 0; trackIndex < trackCount; trackIndex++) {
        if (toTrackKind(demuxer.getTrackKind(trackIndex)) === TrackKind.AUDIO) {
            audioTrack = trackIndex
            break
        }
    }
    Assert.isTrue(audioTrack >= 0, "fixture must have an audio track")

    const sample = new DirectBuffer(AUDIO_SAMPLE_CAPACITY)
    const info = new DirectBuffer(32)
    const pcm = new DirectBuffer(PCM_CAPACITY)
    const decoder = Mp3Decoder.create()
    Assert.equal(decoder.initStreaming(), 0, "initStreaming")

    let totalFrames = 0
    let energy = 0
    let samples = 0
    while (samples < 400) {
        const status = demuxer.readSample(audioTrack, sample.address(), sample.length(), info.address())
        if (status === SampleStatus.EOS.valueOf()) {
            decoder.finishStreaming()
            // Drain whatever the final chunk decodes to.
            while (true) {
                const frames = decoder.decode(pcm.address(), pcm.length())
                if (frames <= 0) break
                totalFrames += frames
            }
            break
        }
        Assert.equal(status, SampleStatus.OK.valueOf(), `readSample ${samples}: ${demuxer.getLastError()}`)
        const sampleInfo = VideoSampleInfo.fromInfoArray(info)
        decoder.feed(sample.address(), sampleInfo.sizeBytes)
        samples++
        while (true) {
            const frames = decoder.decode(pcm.address(), pcm.length())
            if (frames <= 0) break
            totalFrames += frames
            if (energy === 0) {
                // First decoded block must be a sine tone, not silence.
                let sum = 0
                for (let index = 0; index < 512; index++) {
                    const magnitude = pcm.readInt16(index * 2)
                    sum += magnitude < 0 ? -magnitude : magnitude
                }
                energy = sum
            }
        }
    }

    // Each MP3 sample is one MP3 frame (1152 PCM samples), so a full decode
    // yields ~1152 frames per sample. A dr_mp3 streaming regression once
    // latched streamLength to the fed-buffer size and read 0 bytes after the
    // ~11-frame init window (~12k frames total) — require most samples decoded.
    Assert.isTrue(totalFrames >= samples * 1000,
        `streaming decode stalled: got ${totalFrames} frames from ${samples} samples`)
    Assert.isTrue(energy > 1000, `decoded PCM must carry signal energy, got ${energy}`)

    const sampleRate = decoder.getSampleRate()
    const channels = decoder.getChannels()
    Assert.isTrue(sampleRate === 44100, `sample rate ${sampleRate}`)
    Assert.equal(channels, 1, `channels`)

    // Mp3Decoder is finalizer-owned (no explicit close on the peer).
    pcm.close()
    info.close()
    sample.close()
    demuxer.close()
    data.close()
}
