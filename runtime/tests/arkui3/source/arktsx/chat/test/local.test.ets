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

import { Assert, Async } from "@koalaui/harness"
import { SmartyClient, SmartyOptions } from 'arktsx.llm'
import { HttpClient } from "arktsx.http-client"
import { Libc } from "arktsx.libc"

function hasCredentials(): boolean {
    const envKey = Libc.getenv("ANTHROPIC_AUTH_TOKEN")
    const envUrl = Libc.getenv("ANTHROPIC_BASE_URL")
    return envKey !== undefined && envKey.length > 0 &&
           envUrl !== undefined && envUrl.length > 0
}

function resolveProvider(baseUrl: string): string {
    if (baseUrl.includes("deepseek")) return "deepseek"
    if (baseUrl.includes("glm") || baseUrl.includes("bigmodel")) return "glm"
    return "anthropic"
}

function fixDeepSeekUrl(baseUrl: string): string {
    if (baseUrl.includes("deepseek") &&
        baseUrl.includes("api.deepseek.com") &&
        !baseUrl.includes("/v1/chat/completions")) {
        return "https://api.deepseek.com/v1/chat/completions"
    }
    return baseUrl
}

export async function main(): Promise<void> {
    await Async.suite("LocalSmarty", async () => {
        const envKey = Libc.getenv("ANTHROPIC_AUTH_TOKEN") ?? ""
        const envUrl = Libc.getenv("ANTHROPIC_BASE_URL") ?? ""

        await Async.test.conditional(
            hasCredentials(),
            "sends message via local SMARTY proxy",
            async (): Promise<void> => {
                const baseUrl = fixDeepSeekUrl(envUrl)
                const provider = resolveProvider(baseUrl)

                const httpClient = new HttpClient()
                try {
                    const options = new SmartyOptions(envKey, baseUrl)
                    options.smartyEndpoint = "http://localhost:4000/smarty"
                    options.timeout = 30000
                    options.connectTimeout = 3000
                    options.provider = provider

                    const client = new SmartyClient(httpClient, options)
                    try {
                        const response = await client.sendMessage("Hello, tell me about China", true)
                        Assert.isTrue(response.length > 0, "response should not be empty")
                    } finally {
                        client.shutdown()
                    }
                } finally {
                    httpClient.shutdown()
                }
            }
        )
    })
}
