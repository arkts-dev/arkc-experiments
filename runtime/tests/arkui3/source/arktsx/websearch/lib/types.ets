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

export enum SearchProvider {
    Google = 0,
    Yandex = 1,
}

export function searchProviderToString(provider: SearchProvider): string {
    switch (provider) {
        case SearchProvider.Google: return "google"
        case SearchProvider.Yandex: return "yandex"
        default: throw new Error(`Unknown search provider id: ${provider}`)
    }
}

export function parseSearchProvider(value: string): SearchProvider {
    const normalized = value.trim().toLowerCase()
    if (normalized === "google") return SearchProvider.Google
    if (normalized === "yandex") return SearchProvider.Yandex
    throw new Error(`Unknown search provider: ${value}`)
}

export class SearchRequest {
    query: string = ""
    count?: int = undefined
    offset?: int = undefined
    safeSearch?: boolean = undefined
    language?: string = undefined
    region?: string = undefined
}

export class SearchResult {
    title: string = ""
    url: string = ""
    snippet: string = ""
    domain?: string = undefined
    rank: int = 0
}

export class SearchResponse {
    provider: string = ""
    results: Array<SearchResult> = []
    totalResults?: long = undefined
}
