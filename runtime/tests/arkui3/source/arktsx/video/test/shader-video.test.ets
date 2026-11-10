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

import { Assert } from "@koalaui/harness"
import { ShaderVideo, ShaderVideoSource } from "arktsx.video"

const validSksl = `\
uniform float iTime;
uniform float2 iResolution;
half4 main(float2 fragCoord) {
    float2 uv = fragCoord / iResolution;
    float t = iTime * 0.5;
    vec3 col = vec3(0.5 + 0.5 * sin(t + uv.xyx + vec3(0,2,4)));
    return half4(col, 1.0);
}`

const invalidSksl = `this is not valid SKSL!!!`

export function main(): void {
    // Should compile valid SKSL shader
    const source1 = new ShaderVideoSource(validSksl)
    const video1 = new ShaderVideo(source1)
    Assert.isTrue(video1.isCompiled)
    video1.close()

    // Should report error for invalid SKSL
    const source2 = new ShaderVideoSource(invalidSksl)
    const video2 = new ShaderVideo(source2)
    Assert.isFalse(video2.isCompiled)
    Assert.isTrue(video2.error.length > 0)
    video2.close()

    // Should accept custom uniforms
    const source3 = new ShaderVideoSource(validSksl)
    source3.setFloat("speed", 2.0)
    source3.setFloat2("offset", 0.5, 0.3)
    const video3 = new ShaderVideo(source3)
    Assert.isTrue(video3.isCompiled)
    video3.close()

    // Should support updating uniforms
    const source4 = new ShaderVideoSource(validSksl)
    const video4 = new ShaderVideo(source4)
    video4.setUniform("speed", 3.0)
    video4.setUniform("speed", 4.0) // override
    Assert.isTrue(video4.isCompiled)
    video4.close()

    // Should handle close gracefully
    const source5 = new ShaderVideoSource(validSksl)
    const video5 = new ShaderVideo(source5)
    video5.close()
    Assert.isFalse(video5.isCompiled)

    console.log("ShaderVideo tests passed")
}
