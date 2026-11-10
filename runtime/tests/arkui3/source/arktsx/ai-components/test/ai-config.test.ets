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
import {
    LlmVendor,
    getAIConfig,
    parseLlmVendor,
    llmVendorToString,
    aiConfigTemplates,
} from "arktsx.ai-components"

export function main(): void {
    // Config assembly from just an API key.
    const glm = getAIConfig(LlmVendor.GLM, "test-key")
    Assert.equal(glm.vendor, LlmVendor.GLM)
    Assert.isTrue(glm.apiKey === "test-key", "api key should be set")
    Assert.isTrue(glm.text.model.length > 0, "GLM text model should be non-empty")
    Assert.isTrue(glm.vision.model.length > 0, "GLM vision model should be non-empty")
    Assert.isTrue(glm.imageGeneration.model.length > 0, "GLM image model should be non-empty")

    // Optional text-model override.
    const custom = getAIConfig(LlmVendor.DeepSeek, "k", "my-model")
    Assert.equal(custom.text.model, "my-model")

    // Vendor <-> string mapping.
    Assert.equal(parseLlmVendor("openrouter"), LlmVendor.OpenRouter)
    Assert.equal(parseLlmVendor("ChatGPT"), LlmVendor.OpenAI)
    Assert.equal(llmVendorToString(LlmVendor.OpenAI), "openai")
    Assert.equal(llmVendorToString(LlmVendor.GLM), "glm")

    // Four predefined vendor templates.
    Assert.equal(aiConfigTemplates().length, 6)
}
