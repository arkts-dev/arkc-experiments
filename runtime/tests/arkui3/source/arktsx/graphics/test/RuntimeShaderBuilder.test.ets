/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
import { RuntimeShaderBuilder, RuntimeEffect } from "arktsx.graphics"

export function main(): void {
    suite("RuntimeShaderBuilder") {
        const sksl = `
            uniform float gValue;
            half4 main(float2 coord) {
                return half4(gValue, 0, 0, 1);
            }
        `

        test("makeFromRuntimeEffect") {
            const effect = RuntimeEffect.makeForShader(sksl)
            Assert.isDefined(effect)
            const builder = RuntimeShaderBuilder.makeFromRuntimeEffect(effect!)
            Assert.isDefined(builder)
        }

        test("uniformFloat") {
            const effect = RuntimeEffect.makeForShader(sksl)
            Assert.isDefined(effect)
            const builder = RuntimeShaderBuilder.makeFromRuntimeEffect(effect!)
            builder.uniformFloat("gValue", 0.5f)
        }

        test("uniformInt") {
            const intSksl = `
                uniform int gInt;
                half4 main(float2 coord) {
                    return half4(float(gInt) / 255.0, 0, 0, 1);
                }
            `
            const effect = RuntimeEffect.makeForShader(intSksl)
            Assert.isDefined(effect)
            const builder = RuntimeShaderBuilder.makeFromRuntimeEffect(effect!)
            builder.uniformInt("gInt", 128)
        }
    }
}
