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
import { nullptr } from "@koalaui/interop"
import { MediaCodec, VideoError, hasDecoderBackend, createDecoderSession } from "arktsx.video"
import { registerGav1Backend } from "arktsx.video-codec-gav1"

export function testGav1BackendRegistration(): void {
    registerGav1Backend()
    Assert.isTrue(hasDecoderBackend(MediaCodec.AV1), "AV1 backend should be registered")

    const session = createDecoderSession(MediaCodec.AV1)
    Assert.isNotNull(session, "createDecoderSession(AV1) should return a session")

    // Empty config is rejected as INVALID_ARGUMENT before anything else.
    const code = session.configure(nullptr, 0, 0)
    Assert.equal(code, VideoError.INVALID_ARGUMENT.valueOf(), "empty configure() should be INVALID_ARGUMENT")

    session.close()
    console.log("gav1 backend registration test passed")
}

export function testGav1BackendMissingState(): void {
    Assert.isFalse(hasDecoderBackend(MediaCodec.AAC), "AAC must have no backend registered")
    let threw = false
    try {
        createDecoderSession(MediaCodec.AAC)
    } catch (e) {
        threw = true
        console.log(`expected throw: ${e}`)
    }
    Assert.isTrue(threw, "createDecoderSession for an unregistered codec must throw")
    console.log("gav1 backend missing-backend state test passed")
}

export function main(): void {
    testGav1BackendRegistration()
    testGav1BackendMissingState()
}
