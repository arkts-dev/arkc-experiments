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

import { HttpClient } from "arktsx.http-client"
import { getAIConfig, LlmVendor, MediaResult } from "arktsx.llm"
import { Libc } from "arktsx.libc"
import { AIController } from "arktsx.ai-components"
import { TranslateRequest, TranslateResult } from "arktsx.translate"

function env(name: string): string {
    const v = Libc.getenv(name)
    if (v !== undefined && v.length > 0) return v.trim()
    return ""
}

export function main(): void {
    Libc.initCrashHandlers()
    waitForCompletion(async () => {
        const dsKey = env("DEEPSEEK_API_KEY")
        const yaKey = env("YANDEX_API_KEY")
        const yaFolder = env("YANDEX_FOLDER_ID")
        if (dsKey.length === 0 && yaKey.length === 0) {
            console.log("skip: no DEEPSEEK_API_KEY or YANDEX_API_KEY")
            return
        }
        const http = new HttpClient()
        const vendor = yaKey.length > 0 ? LlmVendor.Yandex : LlmVendor.DeepSeek
        const key = yaKey.length > 0 ? yaKey : dsKey
        const config = getAIConfig(vendor, key)
        config.folderId = yaFolder
        const controller = new AIController(http, config)

        console.log("=== CLI generation (real API calls) ===")

        const text = await controller.generateText("Explain memoization in one sentence", "English", 20)
        console.log(`[text] ${text}`)

        const req = new TranslateRequest()
        req.text = "Hello, how are you today?"
        req.from = "auto"
        req.to = "ru"
        const tr = await controller.translate(req)
        console.log(`[translate ${tr.detectedLanguage}->ru] ${tr.text}`)

        if (yaKey.length > 0) {
            const speech = await controller.generateSpeech("Привет мир", 20)
            console.log(`[speech] ${speech.mimeType}, ${speech.data !== undefined ? speech.data!.length() : 0} bytes`)

            const image = await controller.generateImage("a red cat sitting on a chair", "512x512")
            console.log(`[image] url=${image.url.length > 0 ? "yes" : "no"} data=${image.data !== undefined ? image.data!.length() : 0} bytes`)
        }

        console.log("=== done ===")
        controller.shutdown()
        http.shutdown()
    })
}
