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
import { getAIConfig, LlmVendor } from "arktsx.llm"
import { Libc } from "arktsx.libc"
import { TranslateService, TranslateRequest, TranslateResult, TranslatedDate, languageLabel, LANGUAGES } from "arktsx.translate"

function getDeepseekApiKey(): string | undefined {
    const key = Libc.getenv("DEEPSEEK_API_KEY")
    if (key && key.length > 0) {
        return key.trim()
    }
    return undefined
}

function getGlmApiKey(): string | undefined {
    const key = Libc.getenv("GLM_API_KEY")
    if (key && key.length > 0) {
        return key.trim()
    }
    return undefined
}

export async function main(): Promise<void> {
    Libc.initCrashHandlers()
    testLanguageRegistry()
    testRequestDefaults()
    testResultDefaults()
    testTranslatedDate()
    await testTranslateReal()
    await testTranslateGlmReal()
    await testTranslateAutoDetectReal()
    await testDetectLanguageReal()
    await testTranslateBatchReal()
    await testTranslateStreamReal()
}

function testLanguageRegistry(): void {
    Assert.equal(languageLabel("en"), "English")
    Assert.equal(languageLabel("zh"), "Chinese")
    Assert.equal(languageLabel("fr"), "French")
    Assert.equal(languageLabel("auto"), undefined)
    Assert.equal(languageLabel("zz"), undefined)
    Assert.isTrue(LANGUAGES["ja"] !== undefined, "LANGUAGES should expose the registry")
}

function testRequestDefaults(): void {
    const request = new TranslateRequest()
    Assert.equal(request.text, "")
    Assert.equal(request.from, "auto")
    Assert.equal(request.to, "en")
    Assert.equal(request.style, "")
    Assert.equal(request.glossary, undefined)
    Assert.equal(request.context, undefined)
}

function testResultDefaults(): void {
    const result = new TranslateResult()
    Assert.equal(result.text, "")
    Assert.equal(result.detectedLanguage, "")
    Assert.equal(result.model, "")
}

function testTranslatedDate(): void {
    const date = new TranslatedDate(2026, 9, 6)
    Assert.equal(date.format("en"), "September 6, 2026")
    Assert.equal(date.format("fr"), "6 septembre 2026")
    Assert.equal(date.format("de"), "6. September 2026")
    Assert.equal(date.format("es"), "6 de septiembre de 2026")
    Assert.equal(date.format("ru"), "6 сентября 2026")
    Assert.equal(date.format("zh"), "2026年9月6日")
    Assert.equal(date.format("ja"), "2026年9月6日")
    Assert.equal(date.format("ko"), "2026년 9월 6일")
    Assert.equal(date.format("xx"), "2026-09-06")
}

async function testTranslateReal(): Promise<void> {
    const key = getDeepseekApiKey()
    if (key === undefined) {
        console.log("⏭️  Skipping testTranslateReal: no DEEPSEEK_API_KEY")
        return
    }
    const http = new HttpClient()
    const service = new TranslateService(http, getAIConfig(LlmVendor.DeepSeek, key))
    const request = new TranslateRequest()
    request.text = "Hello, world."
    request.from = "en"
    request.to = "zh"
    const result = await service.translate(request)
    Assert.isTrue(result.text.length > 0, "translation should be non-empty")
    Assert.equal(result.detectedLanguage, "", "explicit from should not detect language")
    Assert.isTrue(result.model.length > 0, "result should carry the model id")
    service.shutdown()
    http.shutdown()
    console.log(`✓ testTranslateReal passed ("${result.text}", ${result.model})`)
}

async function testTranslateGlmReal(): Promise<void> {
    const key = getGlmApiKey()
    if (key === undefined) {
        console.log("⏭️  Skipping testTranslateGlmReal: no GLM_API_KEY")
        return
    }
    const http = new HttpClient()
    const service = new TranslateService(http, getAIConfig(LlmVendor.GLM, key))
    const request = new TranslateRequest()
    request.text = "Hello, world."
    request.from = "en"
    request.to = "zh"
    const result = await service.translate(request)
    Assert.isTrue(result.text.length > 0, "GLM translation should be non-empty")
    service.shutdown()
    http.shutdown()
    console.log(`✓ testTranslateGlmReal passed ("${result.text}")`)
}

async function testTranslateAutoDetectReal(): Promise<void> {
    const key = getDeepseekApiKey()
    if (key === undefined) {
        console.log("⏭️  Skipping testTranslateAutoDetectReal: no DEEPSEEK_API_KEY")
        return
    }
    const http = new HttpClient()
    const service = new TranslateService(http, getAIConfig(LlmVendor.DeepSeek, key))
    const request = new TranslateRequest()
    request.text = "Bonjour tout le monde."
    request.from = "auto"
    request.to = "en"
    const result = await service.translate(request)
    Assert.isTrue(result.text.length > 0, "auto-detect translation should be non-empty")
    Assert.isTrue(result.detectedLanguage.length >= 2, "auto should fill detectedLanguage")
    service.shutdown()
    http.shutdown()
    console.log(`✓ testTranslateAutoDetectReal passed (detected "${result.detectedLanguage}", "${result.text}")`)
}

async function testDetectLanguageReal(): Promise<void> {
    const key = getDeepseekApiKey()
    if (key === undefined) {
        console.log("⏭️  Skipping testDetectLanguageReal: no DEEPSEEK_API_KEY")
        return
    }
    const http = new HttpClient()
    const service = new TranslateService(http, getAIConfig(LlmVendor.DeepSeek, key))
    const detected = await service.detectLanguage("Bonjour tout le monde.")
    Assert.isTrue(detected.length >= 2, "detected code should be non-empty")
    service.shutdown()
    http.shutdown()
    console.log(`✓ testDetectLanguageReal passed ("${detected}")`)
}

async function testTranslateBatchReal(): Promise<void> {
    const key = getDeepseekApiKey()
    if (key === undefined) {
        console.log("⏭️  Skipping testTranslateBatchReal: no DEEPSEEK_API_KEY")
        return
    }
    const http = new HttpClient()
    const service = new TranslateService(http, getAIConfig(LlmVendor.DeepSeek, key))
    const results = await service.translateBatch(["Hello", "Goodbye", "Thank you"], "zh", "en")
    Assert.equal(results.length, 3)
    for (let i = 0; i < results.length; i++) {
        Assert.isTrue(results[i].text.length > 0, `batch[${i}] should be non-empty`)
    }
    service.shutdown()
    http.shutdown()
    console.log(`✓ testTranslateBatchReal passed (${results.length} translations)`)
}

async function testTranslateStreamReal(): Promise<void> {
    const key = getDeepseekApiKey()
    if (key === undefined) {
        console.log("⏭️  Skipping testTranslateStreamReal: no DEEPSEEK_API_KEY")
        return
    }
    const http = new HttpClient()
    const service = new TranslateService(http, getAIConfig(LlmVendor.DeepSeek, key))
    const request = new TranslateRequest()
    request.text = "Good morning."
    request.from = "en"
    request.to = "fr"
    const reader = await service.translateStream(request)
    let full = ""
    while (true) {
        const chunk = await reader.read()
        if (chunk === undefined) {
            break
        }
        full += chunk
    }
    reader.close()
    Assert.isTrue(full.length > 0, "streamed translation should be non-empty")
    service.shutdown()
    http.shutdown()
    console.log(`✓ testTranslateStreamReal passed ("${full}")`)
}
