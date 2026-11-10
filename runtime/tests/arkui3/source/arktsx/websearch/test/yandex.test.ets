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
import { Base64 } from "arktsx.io"
import {
    buildYandexBody,
    parseYandexResponse,
    SearchRequest,
    WebSearchError,
    YandexSearchOptions,
    yandexRequestError,
} from "arktsx.websearch"

const yandexResultsXml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n" +
    "<yandexsearch>\n <response>\n  <results>\n   <grouping>\n" +
    "    <group>\n     <doc>\n      <url>https://example.com/a</url>\n" +
    "      <title>Result <hlword>one</hlword> title</title>\n" +
    "      <headline>Headline A</headline>\n" +
    "      <passages><passage>First <hlword>passage</hlword></passage>" +
    "<passage>Second passage</passage></passages>\n" +
    "      <domain>example.com</domain>\n     </doc>\n    </group>\n" +
    "    <group>\n     <doc>\n      <url>https://example.org/b</url>\n" +
    "      <title>Plain title</title>\n" +
    "      <passages><passage>Only passage</passage></passages>\n" +
    "      <domain>example.org</domain>\n     </doc>\n    </group>\n" +
    "   </grouping>\n  </results>\n </response>\n</yandexsearch>"

function yandexOptions(): YandexSearchOptions {
    const options = new YandexSearchOptions()
    options.apiKey = "K"
    options.folderId = "F"
    return options
}

function envelopeOf(xml: string): string {
    const element = new jsonx.JsonElement()
    element.setElement("rawData", jsonx.JsonElement.createString(Base64.encodeString(xml)))
    return JSON.stringifyJsonElement(element)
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

function assertStringField(parent: jsonx.JsonElement, key: string, expected: string): void {
    const value = parent.tryGetElement(key)
    Assert.isTrue(value !== undefined, `field '${key}' should be present`)
    Assert.strictEqual(value!.jsonType, jsonx.JsonType.JsonString, `field '${key}' must be a JSON string`)
    Assert.strictEqual(value!.asString(), expected)
}

export function main(): void {
    suite("buildYandexBody", () => {
        test("numeric fields are JSON strings", () => {
            const request = new SearchRequest()
            request.query = "тест"
            request.count = 5
            request.offset = 5
            request.safeSearch = true
            const body = buildYandexBody(yandexOptions(), request)
            const parsed = JSON.parseJsonElement(JSON.stringifyJsonElement(body))

            const query = parsed.tryGetElement("query")
            Assert.isTrue(query !== undefined)
            assertStringField(query!, "searchType", "SEARCH_TYPE_COM")
            assertStringField(query!, "queryText", "тест")
            assertStringField(query!, "familyMode", "FAMILY_MODE_STRICT")
            assertStringField(query!, "page", "1")

            const groupSpec = parsed.tryGetElement("groupSpec")
            Assert.isTrue(groupSpec !== undefined)
            assertStringField(groupSpec!, "groupMode", "GROUP_MODE_FLAT")
            assertStringField(groupSpec!, "groupsOnPage", "5")
            assertStringField(groupSpec!, "docsInGroup", "1")

            assertStringField(parsed, "maxPassages", "3")
            assertStringField(parsed, "l10n", "LOCALIZATION_EN")
            assertStringField(parsed, "folderId", "F")
            assertStringField(parsed, "responseFormat", "FORMAT_XML")
        })

        test("zero offset is page 0 without safe search override", () => {
            const request = new SearchRequest()
            request.query = "q"
            const parsed = JSON.parseJsonElement(JSON.stringifyJsonElement(buildYandexBody(yandexOptions(), request)))
            const query = parsed.tryGetElement("query")
            Assert.isTrue(query !== undefined)
            assertStringField(query!, "page", "0")
            assertStringField(query!, "familyMode", "FAMILY_MODE_MODERATE")
        })

        test("russian language selects the ru search type", () => {
            const request = new SearchRequest()
            request.query = "q"
            request.language = "ru"
            const parsed = JSON.parseJsonElement(JSON.stringifyJsonElement(buildYandexBody(yandexOptions(), request)))
            const query = parsed.tryGetElement("query")
            Assert.isTrue(query !== undefined)
            assertStringField(query!, "searchType", "SEARCH_TYPE_RU")
            assertStringField(parsed, "l10n", "LOCALIZATION_RU")
        })
    })

    suite("parseYandexResponse", () => {
        test("results with inline hlword markup and passages", () => {
            const response = parseYandexResponse(envelopeOf(yandexResultsXml))
            Assert.strictEqual(response.provider, "yandex")
            Assert.strictEqual(response.results.length, 2)
            Assert.strictEqual(response.results[0].title, "Result one title")
            Assert.strictEqual(response.results[0].url, "https://example.com/a")
            Assert.strictEqual(response.results[0].snippet, "First passage")
            Assert.strictEqual(response.results[0].domain, "example.com")
            Assert.strictEqual(response.results[0].rank, 0)
            Assert.strictEqual(response.results[1].title, "Plain title")
            Assert.strictEqual(response.results[1].snippet, "Only passage")
            Assert.strictEqual(response.results[1].rank, 1)
            Assert.isTrue(response.totalResults === undefined)
        })

        test("headline is the snippet fallback", () => {
            const xml = "<yandexsearch><response><results><grouping><group><doc>" +
                "<url>https://example.com/x</url><title>T</title><headline>Headline text</headline>" +
                "</doc></group></grouping></results></response></yandexsearch>"
            const response = parseYandexResponse(envelopeOf(xml))
            Assert.strictEqual(response.results.length, 1)
            Assert.strictEqual(response.results[0].snippet, "Headline text")
        })

        test("error code 15 means zero results, not a failure", () => {
            const xml = "<yandexsearch><response><error code=\"15\"/></response></yandexsearch>"
            const response = parseYandexResponse(envelopeOf(xml))
            Assert.strictEqual(response.results.length, 0)
        })

        test("other error codes throw with the code as reason", () => {
            const xml = "<yandexsearch><response><error code=\"18\">Invalid key</error></response></yandexsearch>"
            expectWebSearchError(() => {
                parseYandexResponse(envelopeOf(xml))
            }, "error 18")
        })

        test("malformed XML in rawData throws", () => {
            expectWebSearchError(() => {
                parseYandexResponse(envelopeOf("<<not xml"))
            }, "valid XML document")
        })

        test("missing rawData throws", () => {
            expectWebSearchError(() => {
                parseYandexResponse("{}")
            }, "rawData")
        })
    })

    suite("yandexRequestError", () => {
        test("auth failure has a named message", () => {
            const failure = yandexRequestError(403, "")
            Assert.strictEqual(failure.statusCode, 403)
            Assert.isTrue(failure.message.includes("authentication failed"))
            Assert.strictEqual(failure.provider, "yandex")
        })

        test("rate limit has a named message", () => {
            const failure = yandexRequestError(429, "")
            Assert.isTrue(failure.message.includes("rate limit"))
        })

        test("unknown status keeps the HTTP code", () => {
            const failure = yandexRequestError(500, "oops")
            Assert.strictEqual(failure.message, "HTTP 500")
        })
    })
}
