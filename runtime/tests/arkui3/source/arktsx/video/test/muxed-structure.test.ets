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
import { SampleStatus, TrackKind, toMediaCodec, toTrackKind, VideoSampleInfo, MediaCodec } from "arktsx.video"

// AV1 video + MP3 audio in one MP4: the muxed-container shape the engine's
// audio-master path plays. Asserts the structure the pipeline depends on.
const FIXTURE = "test/fixtures/av1-mp3-testsrc.mp4"

export function main(): void {
    const data = readFileBinarySync(FIXTURE)
    const demuxer = MediaDemuxer.create()
    const openCode = demuxer.open(data.address(), data.length().toLong())
    Assert.equal(openCode, 0, `open failed: ${demuxer.getLastError()}`)

    // Exactly one video (AV1) and one audio (MP3) track, with usable metadata.
    const count = demuxer.getTrackCount()
    Assert.equal(count, 2, `muxed MP4 must have 2 tracks, got ${count}`)
    let videoTrack = -1
    let audioTrack = -1
    for (let trackIndex = 0; trackIndex < count; trackIndex++) {
        if (toTrackKind(demuxer.getTrackKind(trackIndex)) === TrackKind.VIDEO) {
            videoTrack = trackIndex
        } else if (toTrackKind(demuxer.getTrackKind(trackIndex)) === TrackKind.AUDIO) {
            audioTrack = trackIndex
        }
    }
    Assert.isTrue(videoTrack >= 0 && audioTrack >= 0, "muxed MP4 must have a video and an audio track")
    Assert.equal(toMediaCodec(demuxer.getTrackCodec(videoTrack)), MediaCodec.AV1, "video codec")
    Assert.equal(toMediaCodec(demuxer.getTrackCodec(audioTrack)), MediaCodec.MP3, "audio codec")
    Assert.isTrue(demuxer.getTrackWidth(videoTrack) > 0 && demuxer.getTrackHeight(videoTrack) > 0, "video dims")
    Assert.isTrue(demuxer.getTrackSampleRate(audioTrack) > 0, "audio sample rate")
    Assert.isTrue(demuxer.getTrackChannels(audioTrack) > 0, "audio channels")

    // The av1C config (sequence header) must be exposed for decoder setup.
    const config = new DirectBuffer(4096)
    const configLength = demuxer.getTrackConfig(videoTrack, config.address(), config.length())
    Assert.isTrue(configLength > 0, `video config must be exposed: ${demuxer.getLastError()}`)

    // First video sample decodes-order-clean: OK status, keyframe-flagged.
    const sample = new DirectBuffer(1024 * 1024)
    const info = new DirectBuffer(32)
    const status = demuxer.readSample(videoTrack, sample.address(), sample.length(), info.address())
    Assert.equal(status, SampleStatus.OK.valueOf(), `first sample: ${demuxer.getLastError()}`)
    const sampleInfo = VideoSampleInfo.fromInfoArray(info)
    Assert.isTrue(sampleInfo.sizeBytes > 0, "first sample size")
    Assert.isTrue(sampleInfo.isKeyframe(), "first sample must be a keyframe")

    config.close()
    sample.close()
    info.close()
    demuxer.close()
    data.close()
}
