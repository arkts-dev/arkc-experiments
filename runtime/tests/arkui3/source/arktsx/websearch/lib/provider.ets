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

import { HttpClientInterface, HttpResponse } from "arktsx.http-client"
import { SearchRequest, SearchResponse } from "./types"
import { WebSearchError } from "./errors"

// The enum SearchProvider owns the short name, so the base class is named
// BaseSearchProvider (the same resolution llm's BaseClient uses).
export abstract class BaseSearchProvider {
    protected readonly httpClient: HttpClientInterface
    private static readonly maxResponseBytes: int = 32 * 1024 * 1024

    constructor(httpClient: HttpClientInterface) {
        this.httpClient = httpClient
    }

    abstract name(): string

    abstract search(request: SearchRequest): Promise<SearchResponse>

    protected async readBody(response: HttpResponse): Promise<string> {
        const chunks: Array<string> = []
        let total: int = 0
        while (true) {
            const chunk = await response.reader.read()
            if (chunk === undefined) {
                break
            }
            total += chunk.length
            if (total > BaseSearchProvider.maxResponseBytes) {
                await response.reader.close()
                throw new WebSearchError(this.name(), `Response body exceeds ${BaseSearchProvider.maxResponseBytes} bytes`)
            }
            chunks.push(chunk)
        }
        await response.reader.close()
        return chunks.join("")
    }
}

// Local equivalents of cdp/qa's jsonx-utils accessors: importing either would
// invert the dependency graph for two five-line helpers.
export function readString(element: jsonx.JsonElement, key: string): string {
    const value = element.tryGetElement(key)
    if (value === undefined) {
        return ""
    }
    if (value.jsonType !== jsonx.JsonType.JsonString) {
        return ""
    }
    return value.asString()
}

export function optString(element: jsonx.JsonElement, key: string): string | undefined {
    const value = element.tryGetElement(key)
    if (value === undefined) {
        return undefined
    }
    if (value.jsonType !== jsonx.JsonType.JsonString) {
        return undefined
    }
    return value.asString()
}
