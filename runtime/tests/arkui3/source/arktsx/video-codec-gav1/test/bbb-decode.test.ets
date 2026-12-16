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
import { readFileBinarySync, DirectBuffer } from "arktsx.io"
import { MediaDemuxer, SampleStatus, VideoSampleInfo, createDecoderSession, MediaCodec, DecodeStatus } from "arktsx.video"
import { registerGav1Backend } from "arktsx.video-codec-gav1"

// End-to-end over the muxed fixture: MP4 demux → av1C config through the
// registry → gav1 decode. Pins that the registry path decodes real content
// (non-black output), not just the raw IVF fixtures. Reads the first 10
// samples of the 120-frame file.
const FIXTURE = "../video/test/fixtures/av1-mp3-testsrc.mp4"
const EXPECTED_SAMPLES = 10

export function main(): void {
    registerGav1Backend()
    const data = readFileBinarySync(FIXTURE)
    const demuxer = MediaDemuxer.create()
    Assert.equal(demuxer.open(data.address(), data.length().toLong()), 0, "open")
    const config = new DirectBuffer(4096)
    const configLength = demuxer.getTrackConfig(0, config.address(), config.length())
    Assert.isTrue(configLength > 0, `config must be exposed: ${demuxer.getLastError()}`)
    const session = createDecoderSession(MediaCodec.AV1)
    Assert.equal(session.configure(config.address(), configLength, 1), 0, "configure")
    const sample = new DirectBuffer(1024 * 1024)
    const info = new DirectBuffer(32)
    const rgba = new DirectBuffer(320 * 180 * 4)
    let frames = 0
    let firstMeanRed = 0
    for (let sampleIndex = 0; sampleIndex < EXPECTED_SAMPLES; sampleIndex++) {
        const status = demuxer.readSample(0, sample.address(), sample.length(), info.address())
        Assert.equal(status, SampleStatus.OK.valueOf(), `readSample ${sampleIndex}: ${demuxer.getLastError()}`)
        const sampleInfo = VideoSampleInfo.fromInfoArray(info)
        const decodeStatus = session.decode(sample.address(), sampleInfo.sizeBytes, rgba.address(), rgba.length())
        if (decodeStatus === DecodeStatus.FRAME_READY.valueOf()) {
            frames++
            if (frames === 1) {
                let sum = 0
                for (let pixel = 0; pixel < 512; pixel++) {
                    sum += (rgba.readInt8(pixel * 4) & 0xff)
                }
                firstMeanRed = sum / 512
            }
        } else {
            Assert.equal(decodeStatus, DecodeStatus.NEED_MORE_INPUT.valueOf(),
                `decode ${sampleIndex}: ${session.getLastErrorText()}`)
        }
    }
    // testsrc2 content: 10 samples in decode order must yield 10 frames, and
    // the first frame must carry real luma (not black).
    Assert.equal(frames, EXPECTED_SAMPLES, `decoded frame count`)
    Assert.isTrue(firstMeanRed > 50 && firstMeanRed < 220,
        `first frame mean red channel must be mid-range, got ${firstMeanRed}`)
    session.close()
    demuxer.close()
    data.close()
    config.close()
    sample.close()
    info.close()
    rgba.close()
}
