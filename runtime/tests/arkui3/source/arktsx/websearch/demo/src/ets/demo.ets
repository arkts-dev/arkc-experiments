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

import { Args, Cli, getArgv } from "arktsx.cli"
import { HttpClient } from "arktsx.http-client"
import {
    BaseSearchProvider,
    GoogleSearchOptions,
    GoogleSearchProvider,
    SearchRequest,
    SearchResponse,
    YandexSearchOptions,
    YandexSearchProvider,
    WebSearchError,
    googleSearchOptionsFromEnv,
    yandexSearchOptionsFromEnv,
} from "arktsx.websearch"

function buildCli(): Cli {
    return new Cli("websearch")
        .description("Web search via the Google Custom Search JSON API and the Yandex Search API")
        .version("0.0.1")
        .argument("query", "search query text", true)
        .stringOption("provider", "p", "google, yandex or all (default: all configured)", "all")
        .intOption("count", "n", "results per provider (default 10)", 10)
        .intOption("offset", "o", "0-based result offset (default 0)", 0)
        .flag("safe", "", "enable safe search")
        .stringOption("language", "l", "language code, e.g. en, ru (default: provider default)", "")
        .intOption("timeout", "", "request timeout in milliseconds (default 30000)", 30000)
        .stringOption("google-key", "", "Google API key (overrides GOOGLE_API_KEY)", "")
        .stringOption("google-cx", "", "Google search engine id (overrides GOOGLE_CSE_ID)", "")
        .stringOption("yandex-key", "", "Yandex API key (overrides YANDEX_API_KEY)", "")
        .stringOption("yandex-folder", "", "Yandex folder id (overrides YANDEX_FOLDER_ID)", "")
        .flag("json", "", "print machine-readable JSON instead of text")
}

function nonEmpty(value: string | undefined): string | undefined {
    if (value === undefined) {
        return undefined
    }
    const trimmed = value.trim()
    if (trimmed.length === 0) {
        return undefined
    }
    return trimmed
}

// Command-line flags win over the corresponding environment variables.
function resolveGoogleOptions(args: Args, timeout: int): GoogleSearchOptions | undefined {
    const fromEnv = googleSearchOptionsFromEnv()
    let apiKey = nonEmpty(args.getString("google-key"))
    if (apiKey === undefined && fromEnv !== undefined) {
        apiKey = fromEnv.apiKey
    }
    let engineId = nonEmpty(args.getString("google-cx"))
    if (engineId === undefined && fromEnv !== undefined) {
        engineId = fromEnv.engineId
    }
    if (apiKey === undefined || engineId === undefined) {
        return undefined
    }
    const options = new GoogleSearchOptions()
    options.apiKey = apiKey
    options.engineId = engineId
    options.timeout = timeout
    return options
}

function resolveYandexOptions(args: Args, timeout: int): YandexSearchOptions | undefined {
    const fromEnv = yandexSearchOptionsFromEnv()
    let apiKey = nonEmpty(args.getString("yandex-key"))
    if (apiKey === undefined && fromEnv !== undefined) {
        apiKey = fromEnv.apiKey
    }
    let folderId = nonEmpty(args.getString("yandex-folder"))
    if (folderId === undefined && fromEnv !== undefined) {
        folderId = fromEnv.folderId
    }
    if (apiKey === undefined || folderId === undefined) {
        return undefined
    }
    const options = new YandexSearchOptions()
    options.apiKey = apiKey
    options.folderId = folderId
    options.timeout = timeout
    return options
}

function printResponse(response: SearchResponse): void {
    const total = response.totalResults !== undefined ? ` — about ${response.totalResults!.toString()} results` : ""
    console.log(`\n=== ${response.provider}${total} ===`)
    for (let i: int = 0; i < response.results.length; i++) {
        const result = response.results[i]
        const domain = result.domain !== undefined ? ` (${result.domain})` : ""
        console.log(`${result.rank + 1}. ${result.title}${domain}`)
        console.log(`   ${result.url}`)
        if (result.snippet.length > 0) {
            console.log(`   ${result.snippet}`)
        }
    }
    if (response.results.length === 0) {
        console.log("(no results)")
    }
}

function jsonResponse(response: SearchResponse): string {
    const root = new jsonx.JsonElement()
    root.setElement("provider", jsonx.JsonElement.createString(response.provider))
    if (response.totalResults !== undefined) {
        root.setElement("totalResults", jsonx.JsonElement.createString(response.totalResults!.toString()))
    }
    const items: Array<jsonx.JsonElement> = []
    for (let i: int = 0; i < response.results.length; i++) {
        const result = response.results[i]
        const item = new jsonx.JsonElement()
        item.setElement("rank", jsonx.JsonElement.createInteger(result.rank))
        item.setElement("title", jsonx.JsonElement.createString(result.title))
        item.setElement("url", jsonx.JsonElement.createString(result.url))
        item.setElement("snippet", jsonx.JsonElement.createString(result.snippet))
        if (result.domain !== undefined) {
            item.setElement("domain", jsonx.JsonElement.createString(result.domain!))
        }
        items.push(item)
    }
    root.setElement("results", jsonx.JsonElement.createArray(items))
    return JSON.stringifyJsonElement(root)
}

async function runDemo(args: Args): Promise<void> {
    const query = nonEmpty(args.positional("query"))
    if (query === undefined) {
        console.log("Pass a search query, e.g. CLI_ARGS=\"'openharmony arkts'\" npm run run:demo")
        return
    }
    const timeout = args.getInt("timeout") ?? 30000
    const google = resolveGoogleOptions(args, timeout)
    const yandex = resolveYandexOptions(args, timeout)
    if (google === undefined && yandex === undefined) {
        console.log("No search provider configured.")
        console.log("Set GOOGLE_API_KEY + GOOGLE_CSE_ID and/or YANDEX_API_KEY + YANDEX_FOLDER_ID,")
        console.log("or pass --google-key/--google-cx or --yandex-key/--yandex-folder.")
        return
    }
    const wanted = args.getString("provider") ?? "all"

    const request = new SearchRequest()
    request.query = query
    request.count = args.getInt("count") ?? 10
    request.offset = args.getInt("offset") ?? 0
    if (args.flag("safe")) {
        request.safeSearch = true
    }
    const language = nonEmpty(args.getString("language"))
    if (language !== undefined) {
        request.language = language.toLowerCase()
    }

    const httpClient = new HttpClient()
    try {
        const providers: Array<BaseSearchProvider> = []
        if (wanted === "all" || wanted === "google") {
            if (google !== undefined) {
                providers.push(new GoogleSearchProvider(httpClient, google))
            } else {
                console.log("google: not configured (needs GOOGLE_API_KEY + GOOGLE_CSE_ID or --google-key/--google-cx)")
            }
        }
        if (wanted === "all" || wanted === "yandex") {
            if (yandex !== undefined) {
                providers.push(new YandexSearchProvider(httpClient, yandex))
            } else {
                console.log("yandex: not configured (needs YANDEX_API_KEY + YANDEX_FOLDER_ID or --yandex-key/--yandex-folder)")
            }
        }
        if (providers.length === 0) {
            return
        }
        const asJson = args.flag("json")
        for (let i: int = 0; i < providers.length; i++) {
            try {
                const response = await providers[i].search(request)
                if (asJson) {
                    console.log(jsonResponse(response))
                } else {
                    printResponse(response)
                }
            } catch (e) {
                const failure = e as WebSearchError
                const status = failure.statusCode !== undefined ? ` (HTTP ${failure.statusCode})` : ""
                const reason = failure.reason !== undefined ? ` [${failure.reason}]` : ""
                console.log(`${providers[i].name()}: search failed${status}${reason}: ${failure.message}`)
            }
        }
    } finally {
        httpClient.shutdown()
    }
}

// parse() skips argv[0] as the program name, but getArgv() returns only the
// CLI_ARGS tokens — feed it the program name it expects.
function argvWithProgramName(): string[] {
    const argv = getArgv()
    const result: string[] = ["websearch"]
    for (let i: int = 0; i < argv.length; i++) {
        result.push(argv[i])
    }
    return result
}

export function main(): void {
    const result = buildCli().parse(argvWithProgramName())
    if (result.error !== undefined) {
        return
    }
    waitForCompletion(async () => {
        await runDemo(result.args)
    })
    new StdProcess.ProcessManager().exit(0)
}
