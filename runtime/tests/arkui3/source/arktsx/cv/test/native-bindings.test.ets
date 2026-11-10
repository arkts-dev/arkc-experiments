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

import { Assert, suite, test } from "@koalaui/harness"
import { InferenceSession } from "arktsx.cv"
import { DirectBuffer, encodeStringToDirectBuffer } from "arktsx.io"

// Tiny ncnn models embedded as text/bin. Floats are passed as their int32 bit
// patterns (native-endian), since DirectBuffer exposes int8/int32 access only.

const RELU_PARAM = `7767517
2 2
Input            in0   0 1 in0 0=1 1=1 2=1
ReLU             relu0 1 1 in0 out0 0=0.000000
`

function writeParam(text: string, buf: DirectBuffer): int {
    return encodeStringToDirectBuffer(text, buf)
}

export function main(): void {
    suite("cv native inference") {

        test("ncnn ReLU passes positive through") {
            const session = InferenceSession.create()
            const param = new DirectBuffer(RELU_PARAM.length + 1)
            const paramLen = writeParam(RELU_PARAM, param)
            Assert.equal(session.loadParam(param.address(), paramLen), 0)

            const input = new DirectBuffer(4)
            input.writeInt32(0, 1084227584)  // 5.0f
            Assert.equal(session.setInput(input.address(), 1, 1, 1), 0)

            const out = new DirectBuffer(4)
            Assert.equal(session.run(out.address(), 4), 4)
            Assert.equal(out.readInt32(0), 1084227584)  // 5.0f
            session.close()
        }

        test("ncnn ReLU clamps negative to zero") {
            const session = InferenceSession.create()
            const param = new DirectBuffer(RELU_PARAM.length + 1)
            const paramLen = writeParam(RELU_PARAM, param)
            session.loadParam(param.address(), paramLen)

            const input = new DirectBuffer(4)
            input.writeInt32(0, -1063256064)  // -5.0f
            session.setInput(input.address(), 1, 1, 1)

            const out = new DirectBuffer(4)
            session.run(out.address(), 4)
            Assert.equal(out.readInt32(0), 0)  // 0.0f
            session.close()
        }

        test("DirectBuffer f32/f64 roundtrip") {
            const buf = new DirectBuffer(16)
            buf.writeFloat32(0, 1.5.toFloat())
            buf.writeFloat64(4, 2.5)
            Assert.isTrue(buf.readFloat32(0) === 1.5.toFloat())
            Assert.isTrue(buf.readFloat64(4) === 2.5)
        }
    }
}
