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

import { HttpClientInterface } from "arktsx.http-client"
import { BaseSearchProvider, readString, optString } from "./provider"
import { SearchRequest, SearchResponse, SearchResult } from "./types"
import { WebSearchError } from "./errors"
import { buildQuery, utf8PercentEncode } from "./query"

const GOOGLE_NUM_MAX: int = 10
const GOOGLE_START_MAX: int = 91
const ERROR_DETAIL_MAX: int = 512

export class GoogleSearchOptions {
    apiKey: string = ""
    engineId: string = ""
    baseUrl: string = "https://www.googleapis.com/customsearch/v1"
    timeout: int = 30000
    connectTimeout: int = 10000
}

export class GoogleSearchProvider extends BaseSearchProvider {
    private readonly options: GoogleSearchOptions

    constructor(httpClient: HttpClientInterface, options: GoogleSearchOptions) {
        super(httpClient)
        this.options = options
    }

    name(): string {
        return "google"
    }

    async search(request: SearchRequest): Promise<SearchResponse> {
        const url = buildGoogleUrl(this.options, request)
        const response = await this.httpClient.request(url, "GET", {
            headers: [`X-goog-api-key: ${this.options.apiKey}`],
            timeout: this.options.timeout,
            connectTimeout: this.options.connectTimeout,
        })
        const body = await this.readBody(response)
        const statusCode = await response.getStatusCode()
        if (statusCode < 200 || statusCode >= 300) {
            throw googleRequestError(statusCode, body)
        }
        return parseGoogleResponse(body)
    }
}

export function buildGoogleUrl(options: GoogleSearchOptions, request: SearchRequest): string {
    const pairs: Array<string> = []
    pairs.push(`cx=${utf8PercentEncode(options.engineId)}`)
    pairs.push(`q=${utf8PercentEncode(request.query)}`)
    if (request.count !== undefined) {
        const count = Math.min(GOOGLE_NUM_MAX, Math.max(1, request.count!)).toInt()
        pairs.push(`num=${count.toString()}`)
    }
    if (request.offset !== undefined) {
        const start = Math.min(GOOGLE_START_MAX, Math.max(1, request.offset! + 1)).toInt()
        pairs.push(`start=${start.toString()}`)
    }
    if (request.safeSearch !== undefined) {
        pairs.push(`safe=${request.safeSearch! ? "active" : "off"}`)
    }
    if (request.language !== undefined) {
        if (request.language!.length > 0) {
            if (request.language!.startsWith("lang_")) {
                pairs.push(`lr=${request.language}`)
            } else {
                pairs.push(`lr=lang_${request.language}`)
            }
        }
    }
    if (request.region !== undefined) {
        if (request.region!.length > 0) {
            pairs.push(`gl=${request.region}`)
        }
    }
    return `${options.baseUrl}?${buildQuery(pairs)}`
}

export function parseGoogleResponse(body: string): SearchResponse {
    const root = JSON.parseJsonElement(body)
    const response = new SearchResponse()
    response.provider = "google"
    const searchInformation = root.tryGetElement("searchInformation")
    if (searchInformation !== undefined) {
        const totalResults = searchInformation.tryGetElement("totalResults")
        if (totalResults !== undefined) {
            // The API reports the total as a JSON string ("128", not 128);
            // accumulate digits into a long directly — no double hop.
            if (totalResults.jsonType === jsonx.JsonType.JsonString) {
                response.totalResults = parseLongDigits(totalResults.asString())
            }
        }
    }
    const items = root.tryGetElement("items")
    if (items === undefined) {
        return response
    }
    if (items.jsonType !== jsonx.JsonType.JsonArray) {
        throw new WebSearchError("google", "Unexpected response format: 'items' is not an array")
    }
    const array = items.asArray()
    for (let i: int = 0; i < array.length; i++) {
        const item = array[i]
        if (item.jsonType !== jsonx.JsonType.JsonObject) {
            continue
        }
        const result = new SearchResult()
        result.rank = i
        result.title = readString(item, "title")
        result.url = readString(item, "link")
        result.snippet = readString(item, "snippet")
        const domain = optString(item, "displayLink")
        if (domain !== undefined) {
            result.domain = domain
        }
        response.results.push(result)
    }
    return response
}

export function googleRequestError(statusCode: int, body: string): WebSearchError {
    let message = `HTTP ${statusCode}`
    let reason: string | undefined = undefined
    try {
        const root = JSON.parseJsonElement(body)
        const errorObject = root.tryGetElement("error")
        if (errorObject !== undefined) {
            const messageElement = errorObject.tryGetElement("message")
            if (messageElement !== undefined) {
                if (messageElement.jsonType === jsonx.JsonType.JsonString) {
                    message = messageElement.asString()
                }
            }
            const errors = errorObject.tryGetElement("errors")
            if (errors !== undefined) {
                if (errors.jsonType === jsonx.JsonType.JsonArray) {
                    const array = errors.asArray()
                    if (array.length > 0) {
                        const reasonElement = array[0].tryGetElement("reason")
                        if (reasonElement !== undefined) {
                            if (reasonElement.jsonType === jsonx.JsonType.JsonString) {
                                reason = reasonElement.asString()
                            }
                        }
                    }
                }
            }
        }
    } catch (e) {
        // Error body is not JSON (e.g. an HTML error page from a proxy):
        // the HTTP status alone identifies the failure.
    }
    const detail = body.length > ERROR_DETAIL_MAX ? body.substring(0, ERROR_DETAIL_MAX) : body
    return new WebSearchError("google", message, statusCode, reason, detail)
}

function parseLongDigits(text: string): long {
    let value: long = 0
    for (let i: int = 0; i < text.length; i++) {
        const code = text.charCodeAt(i)
        if (code < 48 || code > 57) {
            continue
        }
        value = value * 10 + (code - 48)
    }
    return value
}
