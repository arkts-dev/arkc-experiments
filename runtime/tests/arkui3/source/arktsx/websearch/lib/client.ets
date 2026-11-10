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
import { GoogleSearchOptions, GoogleSearchProvider } from "./google"
import { YandexSearchOptions, YandexSearchProvider } from "./yandex"
import { BaseSearchProvider } from "./provider"
import { SearchProvider, SearchRequest, SearchResponse, searchProviderToString } from "./types"
import { WebSearchError } from "./errors"

export function createSearchProvider(
    httpClient: HttpClientInterface,
    provider: SearchProvider,
    googleOptions?: GoogleSearchOptions,
    yandexOptions?: YandexSearchOptions
): BaseSearchProvider {
    if (provider === SearchProvider.Google) {
        if (googleOptions === undefined) {
            throw new WebSearchError("google", "Google search requires GoogleSearchOptions")
        }
        return new GoogleSearchProvider(httpClient, googleOptions!)
    }
    if (provider === SearchProvider.Yandex) {
        if (yandexOptions === undefined) {
            throw new WebSearchError("yandex", "Yandex search requires YandexSearchOptions")
        }
        return new YandexSearchProvider(httpClient, yandexOptions!)
    }
    throw new WebSearchError(searchProviderToString(provider), `Unsupported search provider id: ${provider}`)
}

export class WebSearchClient {
    private readonly httpClient: HttpClientInterface
    private readonly providers: Map<string, BaseSearchProvider> = new Map<string, BaseSearchProvider>()

    constructor(httpClient: HttpClientInterface) {
        this.httpClient = httpClient
    }

    configureGoogle(options: GoogleSearchOptions): void {
        this.registerSearchProvider(new GoogleSearchProvider(this.httpClient, options))
    }

    configureYandex(options: YandexSearchOptions): void {
        this.registerSearchProvider(new YandexSearchProvider(this.httpClient, options))
    }

    registerSearchProvider(provider: BaseSearchProvider): void {
        this.providers.set(provider.name(), provider)
    }

    async search(provider: SearchProvider, request: SearchRequest): Promise<SearchResponse> {
        const name = searchProviderToString(provider)
        const registered = this.providers.get(name)
        if (registered === undefined) {
            throw new WebSearchError(name, `Search provider '${name}' is not configured`)
        }
        return registered.search(request)
    }

    // The facade owns the injected client's lifecycle, mirroring how llm's
    // BaseClient shuts down the HttpClient it was constructed with.
    shutdown(): void {
        this.httpClient.shutdown()
    }
}
