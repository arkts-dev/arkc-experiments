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
import { HttpClient } from "arktsx.http-client"
import { getAIConfig, LlmVendor, UnsupportedMediaCapabilityError } from "arktsx.llm"
import { Libc } from "arktsx.libc"
import { TtsService, TtsRequest, voicesForVendor } from "arktsx.tts"

function getGlmApiKey(): string | undefined {
    const key = Libc.getenv("GLM_API_KEY")
    if (key && key.length > 0) {
        return key.trim()
    }
    return undefined
}

function getYandexApiKey(): string | undefined {
    const key = Libc.getenv("YANDEX_API_KEY")
    if (key && key.length > 0) {
        return key.trim()
    }
    return undefined
}

export async function main(): Promise<void> {
    Libc.initCrashHandlers()
    testVoiceCatalog()
    testRequestDefaults()
    testListVoicesMethod()
    await testUnsupportedVendorRejects()
    await testSynthesizeReal()
    await testSynthesizeYandexReal()
}

function testVoiceCatalog(): void {
    const openai = voicesForVendor(LlmVendor.OpenAI)
    Assert.equal(openai.length, 6)
    Assert.equal(openai[0].id, "alloy")
    Assert.equal(voicesForVendor(LlmVendor.GLM).length, 0)
    Assert.equal(voicesForVendor(LlmVendor.DeepSeek).length, 0)
}

function testRequestDefaults(): void {
    const request = new TtsRequest()
    Assert.equal(request.text, "")
    request.text = "hello"
    Assert.equal(request.text, "hello")
}

function testListVoicesMethod(): void {
    const http = new HttpClient()
    const openaiService = new TtsService(http, getAIConfig(LlmVendor.OpenAI, "k"))
    Assert.equal(openaiService.listVoices().length, 6)
    const glmService = new TtsService(http, getAIConfig(LlmVendor.GLM, "k"))
    Assert.equal(glmService.listVoices().length, 0)
    openaiService.shutdown()
    glmService.shutdown()
    http.shutdown()
}

async function testUnsupportedVendorRejects(): Promise<void> {
    const http = new HttpClient()
    const service = new TtsService(http, getAIConfig(LlmVendor.DeepSeek, "test-key"))
    const request = new TtsRequest()
    request.text = "hello"
    let rejected = false
    try {
        await service.synthesize(request)
    } catch (e) {
        rejected = e instanceof UnsupportedMediaCapabilityError
    }
    Assert.isTrue(rejected, "DeepSeek TTS should reject with UnsupportedMediaCapabilityError")
    service.shutdown()
    http.shutdown()
}

async function testSynthesizeReal(): Promise<void> {
    const key = getGlmApiKey()
    if (key === undefined) {
        console.log("⏭️  Skipping testSynthesizeReal: no GLM_API_KEY")
        return
    }
    const http = new HttpClient()
    const service = new TtsService(http, getAIConfig(LlmVendor.GLM, key))
    const request = new TtsRequest()
    request.text = "Hello, world."
    const result = await service.synthesize(request)
    const data = result.data
    Assert.isTrue(data !== undefined, "GLM TTS should return audio data")
    if (data === undefined) {
        return
    }
    Assert.isTrue(data.length() > 0, "audio data should be non-empty")
    Assert.equal(result.mimeType, "audio/pcm")
    const size = data.length()
    data.close()
    service.shutdown()
    http.shutdown()
    console.log(`✓ testSynthesizeReal passed (${size} bytes, ${result.model})`)
}

async function testSynthesizeYandexReal(): Promise<void> {
    const key = getYandexApiKey()
    if (key === undefined) {
        console.log("⏭️  Skipping testSynthesizeYandexReal: no YANDEX_API_KEY")
        return
    }
    const http = new HttpClient()
    const service = new TtsService(http, getAIConfig(LlmVendor.Yandex, key))
    const request = new TtsRequest()
    request.text = "Привет мир"
    const result = await service.synthesize(request)
    const data = result.data
    Assert.isTrue(data !== undefined, "Yandex TTS should return audio data")
    if (data === undefined) {
        return
    }
    Assert.isTrue(data.length() > 0, "audio data should be non-empty")
    const size = data.length()
    data.close()
    service.shutdown()
    http.shutdown()
    console.log(`✓ testSynthesizeYandexReal passed (${size} bytes, ${result.mimeType})`)
}
