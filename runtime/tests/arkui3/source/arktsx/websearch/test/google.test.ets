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

import { Assert, suite, test } from "@koalaui/harness"
import { Libc } from "arktsx.libc"
import { buildGoogleUrl, GoogleSearchOptions, googleRequestError, parseGoogleResponse, SearchRequest, WebSearchError } from "arktsx.websearch"

function googleOptions(): GoogleSearchOptions {
    const options = new GoogleSearchOptions()
    options.apiKey = "K"
    options.engineId = "C"
    options.baseUrl = "https://example.test/search"
    return options
}

function item(title: string, link: string, snippet: string, displayLink: string): jsonx.JsonElement {
    const element = new jsonx.JsonElement()
    element.setElement("title", jsonx.JsonElement.createString(title))
    element.setElement("link", jsonx.JsonElement.createString(link))
    element.setElement("snippet", jsonx.JsonElement.createString(snippet))
    element.setElement("displayLink", jsonx.JsonElement.createString(displayLink))
    return element
}

function expectWebSearchError(action: () => void, match: string): void {
    let caught: Error | undefined = undefined
    try {
        action()
    } catch (e) {
        caught = e as Error
    }
    Assert.isTrue(caught !== undefined, `expected WebSearchError containing '${match}'`)
    Assert.isTrue(caught!.message.includes(match), `message '${caught!.message}' should contain '${match}'`)
    Assert.isTrue(caught instanceof WebSearchError, "should be WebSearchError")
}

export function main(): void {
    // First entry in discovery order. Loading the Libc native module registers
    // it as InteropNativeModule; later suites build DirectBuffers before any
    // Libc call, and without this the runtime tries to load the nonexistent
    // libInteropNativeModule.so.
    Libc.initCrashHandlers()
    suite("buildGoogleUrl", () => {
        test("key, cx and encoded query", () => {
            const options = googleOptions()
            const request = new SearchRequest()
            request.query = "arkts harmony"
            Assert.strictEqual(
                buildGoogleUrl(options, request),
                "https://example.test/search?cx=C&q=arkts%20harmony"
            )
        })

        test("count and offset map to num and start", () => {
            const options = googleOptions()
            const request = new SearchRequest()
            request.query = "q"
            request.count = 5
            request.offset = 5
            Assert.strictEqual(
                buildGoogleUrl(options, request),
                "https://example.test/search?cx=C&q=q&num=5&start=6"
            )
        })

        test("count and offset are clamped", () => {
            const options = googleOptions()
            const request = new SearchRequest()
            request.query = "q"
            request.count = 50
            request.offset = 200
            Assert.strictEqual(
                buildGoogleUrl(options, request),
                "https://example.test/search?cx=C&q=q&num=10&start=91"
            )
        })

        test("safe search, language and region", () => {
            const options = googleOptions()
            const request = new SearchRequest()
            request.query = "q"
            request.safeSearch = true
            request.language = "en"
            request.region = "de"
            Assert.strictEqual(
                buildGoogleUrl(options, request),
                "https://example.test/search?cx=C&q=q&safe=active&lr=lang_en&gl=de"
            )
        })

        test("cyrillic query is UTF-8 percent-encoded", () => {
            const options = googleOptions()
            const request = new SearchRequest()
            request.query = "кот"
            Assert.strictEqual(
                buildGoogleUrl(options, request),
                "https://example.test/search?cx=C&q=%D0%BA%D0%BE%D1%82"
            )
        })
    })

    suite("parseGoogleResponse", () => {
        test("items and string totalResults", () => {
            const root = new jsonx.JsonElement()
            const searchInformation = new jsonx.JsonElement()
            searchInformation.setElement("totalResults", jsonx.JsonElement.createString("128"))
            root.setElement("searchInformation", searchInformation)
            const items: Array<jsonx.JsonElement> = []
            items.push(item("First", "https://a.test/1", "Snippet one", "a.test"))
            items.push(item("Second", "https://b.test/2", "Snippet two", "b.test"))
            root.setElement("items", jsonx.JsonElement.createArray(items))

            const response = parseGoogleResponse(JSON.stringifyJsonElement(root))
            Assert.strictEqual(response.provider, "google")
            Assert.strictEqual(response.results.length, 2)
            Assert.strictEqual(response.results[0].title, "First")
            Assert.strictEqual(response.results[0].url, "https://a.test/1")
            Assert.strictEqual(response.results[0].snippet, "Snippet one")
            Assert.strictEqual(response.results[0].domain, "a.test")
            Assert.strictEqual(response.results[0].rank, 0)
            Assert.strictEqual(response.results[1].rank, 1)
            Assert.strictEqual(response.totalResults!.toString(), "128")
        })

        test("missing items means zero results", () => {
            const root = new jsonx.JsonElement()
            const searchInformation = new jsonx.JsonElement()
            searchInformation.setElement("totalResults", jsonx.JsonElement.createString("0"))
            root.setElement("searchInformation", searchInformation)
            const response = parseGoogleResponse(JSON.stringifyJsonElement(root))
            Assert.strictEqual(response.results.length, 0)
            Assert.strictEqual(response.totalResults!.toString(), "0")
        })
    })

    suite("googleRequestError", () => {
        test("error envelope maps message and reason", () => {
            const errorObject = new jsonx.JsonElement()
            errorObject.setElement("code", jsonx.JsonElement.createInteger(403))
            errorObject.setElement("message", jsonx.JsonElement.createString("Daily Limit Exceeded"))
            const reasons: Array<jsonx.JsonElement> = []
            const reasonEntry = new jsonx.JsonElement()
            reasonEntry.setElement("reason", jsonx.JsonElement.createString("dailyLimitExceeded"))
            reasons.push(reasonEntry)
            errorObject.setElement("errors", jsonx.JsonElement.createArray(reasons))
            const root = new jsonx.JsonElement()
            root.setElement("error", errorObject)

            const failure = googleRequestError(403, JSON.stringifyJsonElement(root))
            Assert.strictEqual(failure.message, "Daily Limit Exceeded")
            Assert.strictEqual(failure.statusCode, 403)
            Assert.strictEqual(failure.reason, "dailyLimitExceeded")
            Assert.strictEqual(failure.provider, "google")
        })

        test("non-JSON error body keeps the HTTP status", () => {
            const failure = googleRequestError(502, "<html>bad gateway</html>")
            Assert.strictEqual(failure.message, "HTTP 502")
            Assert.strictEqual(failure.statusCode, 502)
        })

        test("items of unexpected type is rejected", () => {
            expectWebSearchError(() => {
                parseGoogleResponse("{\"items\": \"nope\"}")
            }, "is not an array")
        })
    })
}
