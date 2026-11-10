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
import { DirectBuffer, readFileBinarySync } from "arktsx.io"
import {
    buildMultipartFormData,
    MultipartField,
    MultipartFile,
    getAIConfig,
    LlmVendor,
    UnsupportedMediaCapabilityError,
} from "arktsx.llm"
import { Libc } from "arktsx.libc"
import { AsrService, AsrRequest } from "arktsx.asr"

function getOpenAiApiKey(): string | undefined {
    const key = Libc.getenv("OPENAI_API_KEY")
    if (key && key.length > 0) {
        return key.trim()
    }
    return undefined
}

function tryReadSampleWav(): DirectBuffer | undefined {
    try {
        return readFileBinarySync("test/sample.wav")
    } catch (e) {
        return undefined
    }
}

function getYandexApiKey(): string | undefined {
    const key = Libc.getenv("YANDEX_API_KEY")
    if (key && key.length > 0) {
        return key.trim()
    }
    return undefined
}

function tryReadSampleLpcm(): DirectBuffer | undefined {
    try {
        return readFileBinarySync("test/sample.lpcm")
    } catch (e) {
        return undefined
    }
}

export function main(): void {
    Libc.initCrashHandlers()
    waitForCompletion(async () => {
        testRequestDefaults()
        testMultipartBuilder()
        await testUnsupportedVendorRejects()
        await testTranscribeReal()
        await testTranscribeYandexReal()
        console.log("[TEST] asr smoke test passed")
    })
}

function testRequestDefaults(): void {
    const request = new AsrRequest()
    Assert.equal(request.mimeType, "")
    Assert.equal(request.filename, "audio.wav")
    request.mimeType = "audio/wav"
    Assert.equal(request.mimeType, "audio/wav")
}

function testMultipartBuilder(): void {
    const field = new MultipartField()
    field.name = "model"
    field.value = "whisper-1"
    const file = new MultipartFile()
    file.name = "file"
    file.filename = "audio.wav"
    file.contentType = "audio/wav"
    const audio = new DirectBuffer(8)
    file.data = audio

    const form = buildMultipartFormData([field], file)
    Assert.isTrue(form.contentType.startsWith("multipart/form-data"), "content type should be multipart")
    Assert.isTrue(form.source.size() > 0, "multipart body should be non-empty")
    form.source.close()
    audio.close()
}

async function testUnsupportedVendorRejects(): Promise<void> {
    const http = new HttpClient()
    const service = new AsrService(http, getAIConfig(LlmVendor.DeepSeek, "test-key"))
    const request = new AsrRequest()
    const audio = new DirectBuffer(8)
    request.audio = audio
    request.mimeType = "audio/wav"
    let rejected = false
    try {
        await service.transcribe(request)
    } catch (e) {
        rejected = e instanceof UnsupportedMediaCapabilityError
    }
    Assert.isTrue(rejected, "DeepSeek ASR should reject with UnsupportedMediaCapabilityError")
    audio.close()
    service.shutdown()
    http.shutdown()
}

async function testTranscribeReal(): Promise<void> {
    const key = getOpenAiApiKey()
    if (key === undefined) {
        console.log("⏭️  Skipping testTranscribeReal: no OPENAI_API_KEY")
        return
    }
    const audio = tryReadSampleWav()
    if (audio === undefined) {
        console.log("⏭️  Skipping testTranscribeReal: no test/sample.wav")
        return
    }
    const http = new HttpClient()
    const service = new AsrService(http, getAIConfig(LlmVendor.OpenAI, key))
    const request = new AsrRequest()
    request.audio = audio
    request.mimeType = "audio/wav"
    request.filename = "sample.wav"
    const result = await service.transcribe(request)
    const size = audio.length()
    Assert.isTrue(result.text.length > 0, "transcription should be non-empty")
    console.log(`✓ testTranscribeReal passed (${size} bytes → ${result.text.length} chars, ${result.model})`)
    audio.close()
    service.shutdown()
    http.shutdown()
}

async function testTranscribeYandexReal(): Promise<void> {
    const key = getYandexApiKey()
    if (key === undefined) {
        console.log("⏭️  Skipping testTranscribeYandexReal: no YANDEX_API_KEY")
        return
    }
    const audio = tryReadSampleLpcm()
    if (audio === undefined) {
        console.log("⏭️  Skipping testTranscribeYandexReal: no test/sample.lpcm")
        return
    }
    const http = new HttpClient()
    const service = new AsrService(http, getAIConfig(LlmVendor.Yandex, key))
    const request = new AsrRequest()
    request.audio = audio
    request.mimeType = "audio/lpcm"
    request.language = "ru-RU"
    const result = await service.transcribe(request)
    Assert.isTrue(result.text.length > 0, "transcription should be non-empty")
    console.log(`✓ testTranscribeYandexReal passed (${result.text.length} chars, ${result.model})`)
    audio.close()
    service.shutdown()
    http.shutdown()
}
