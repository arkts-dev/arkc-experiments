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
import { HttpClient } from "arktsx.http-client"
import {
    GoogleSearchProvider,
    SearchRequest,
    YandexSearchProvider,
    googleSearchOptionsFromEnv,
    yandexSearchOptionsFromEnv,
} from "arktsx.websearch"

// Live network tests: they run only when the provider's env keys are set and
// skip gracefully otherwise (the llm LLMClient.test.ets precedent). The
// harness test() callback is synchronous, so async checks are plain
// functions awaited from the test entry's waitForCompletion.

function skipIfNotConfigured(testName: string, configured: boolean): boolean {
    if (!configured) {
        console.log(`⏭️  Skipping ${testName}: provider is not configured (missing env keys)`)
        return true
    }
    return false
}

export async function testLiveGoogleSearch(): Promise<void> {
    const options = googleSearchOptionsFromEnv()
    if (skipIfNotConfigured("testLiveGoogleSearch", options !== undefined)) {
        return
    }
    const httpClient = new HttpClient()
    try {
        const provider = new GoogleSearchProvider(httpClient, options!)
        const request = new SearchRequest()
        request.query = "openharmony arkts"
        request.count = 5
        const response = await provider.search(request)
        console.log(`[LIVE] google returned ${response.results.length} results`)
        Assert.isTrue(response.results.length > 0, "expected at least one search result")
    } finally {
        httpClient.shutdown()
    }
}

export async function testLiveYandexSearch(): Promise<void> {
    const options = yandexSearchOptionsFromEnv()
    if (skipIfNotConfigured("testLiveYandexSearch", options !== undefined)) {
        return
    }
    const httpClient = new HttpClient()
    try {
        const provider = new YandexSearchProvider(httpClient, options!)
        const request = new SearchRequest()
        request.query = "openharmony arkts"
        request.count = 5
        const response = await provider.search(request)
        console.log(`[LIVE] yandex returned ${response.results.length} results`)
        Assert.isTrue(response.results.length > 0, "expected at least one search result")
    } finally {
        httpClient.shutdown()
    }
}

export async function main(): Promise<void> {
    await testLiveGoogleSearch()
    await testLiveYandexSearch()
}
