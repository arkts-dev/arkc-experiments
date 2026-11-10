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

import { Base64 } from "arktsx.io"
import { HttpClientInterface } from "arktsx.http-client"
import { parseXml, XmlElement, XmlSyntaxError } from "arktsx.xml"
import { BaseSearchProvider, readString } from "./provider"
import { SearchRequest, SearchResponse, SearchResult } from "./types"
import { WebSearchError } from "./errors"

const YANDEX_NO_RESULTS_CODE = "15"
const ERROR_DETAIL_MAX: int = 512

export enum YandexSearchType {
    RU = 0,
    TR = 1,
    COM = 2,
    KK = 3,
    BE = 4,
    UZ = 5,
}

export function yandexSearchTypeToString(value: YandexSearchType): string {
    switch (value) {
        case YandexSearchType.RU: return "SEARCH_TYPE_RU"
        case YandexSearchType.TR: return "SEARCH_TYPE_TR"
        case YandexSearchType.COM: return "SEARCH_TYPE_COM"
        case YandexSearchType.KK: return "SEARCH_TYPE_KK"
        case YandexSearchType.BE: return "SEARCH_TYPE_BE"
        case YandexSearchType.UZ: return "SEARCH_TYPE_UZ"
        default: throw new Error(`Unknown Yandex search type id: ${value}`)
    }
}

export function parseYandexSearchType(value: string): YandexSearchType {
    const normalized = value.trim().toUpperCase()
    if (normalized === "SEARCH_TYPE_RU" || normalized === "RU") return YandexSearchType.RU
    if (normalized === "SEARCH_TYPE_TR" || normalized === "TR") return YandexSearchType.TR
    if (normalized === "SEARCH_TYPE_COM" || normalized === "COM") return YandexSearchType.COM
    if (normalized === "SEARCH_TYPE_KK" || normalized === "KK") return YandexSearchType.KK
    if (normalized === "SEARCH_TYPE_BE" || normalized === "BE") return YandexSearchType.BE
    if (normalized === "SEARCH_TYPE_UZ" || normalized === "UZ") return YandexSearchType.UZ
    throw new Error(`Unknown Yandex search type: ${value}`)
}

export enum YandexFamilyMode {
    NONE = 0,
    MODERATE = 1,
    STRICT = 2,
}

export function yandexFamilyModeToString(value: YandexFamilyMode): string {
    switch (value) {
        case YandexFamilyMode.NONE: return "FAMILY_MODE_NONE"
        case YandexFamilyMode.MODERATE: return "FAMILY_MODE_MODERATE"
        case YandexFamilyMode.STRICT: return "FAMILY_MODE_STRICT"
        default: throw new Error(`Unknown Yandex family mode id: ${value}`)
    }
}

export function parseYandexFamilyMode(value: string): YandexFamilyMode {
    const normalized = value.trim().toUpperCase()
    if (normalized === "FAMILY_MODE_NONE" || normalized === "NONE") return YandexFamilyMode.NONE
    if (normalized === "FAMILY_MODE_MODERATE" || normalized === "MODERATE") return YandexFamilyMode.MODERATE
    if (normalized === "FAMILY_MODE_STRICT" || normalized === "STRICT") return YandexFamilyMode.STRICT
    throw new Error(`Unknown Yandex family mode: ${value}`)
}

export enum YandexLocalization {
    RU = 0,
    UK = 1,
    BE = 2,
    KK = 3,
    TR = 4,
    EN = 5,
}

export function yandexLocalizationToString(value: YandexLocalization): string {
    switch (value) {
        case YandexLocalization.RU: return "LOCALIZATION_RU"
        case YandexLocalization.UK: return "LOCALIZATION_UK"
        case YandexLocalization.BE: return "LOCALIZATION_BE"
        case YandexLocalization.KK: return "LOCALIZATION_KK"
        case YandexLocalization.TR: return "LOCALIZATION_TR"
        case YandexLocalization.EN: return "LOCALIZATION_EN"
        default: throw new Error(`Unknown Yandex localization id: ${value}`)
    }
}

export function parseYandexLocalization(value: string): YandexLocalization {
    const normalized = value.trim().toUpperCase()
    if (normalized === "LOCALIZATION_RU" || normalized === "RU") return YandexLocalization.RU
    if (normalized === "LOCALIZATION_UK" || normalized === "UK") return YandexLocalization.UK
    if (normalized === "LOCALIZATION_BE" || normalized === "BE") return YandexLocalization.BE
    if (normalized === "LOCALIZATION_KK" || normalized === "KK") return YandexLocalization.KK
    if (normalized === "LOCALIZATION_TR" || normalized === "TR") return YandexLocalization.TR
    if (normalized === "LOCALIZATION_EN" || normalized === "EN") return YandexLocalization.EN
    throw new Error(`Unknown Yandex localization: ${value}`)
}

export class YandexSearchOptions {
    apiKey: string = ""
    folderId: string = ""
    searchType: YandexSearchType = YandexSearchType.COM
    l10n: YandexLocalization = YandexLocalization.EN
    familyMode: YandexFamilyMode = YandexFamilyMode.MODERATE
    maxPassages: int = 3
    baseUrl: string = "https://searchapi.api.cloud.yandex.net/v2/web/search"
    timeout: int = 30000
    connectTimeout: int = 10000
}

export class YandexSearchProvider extends BaseSearchProvider {
    private readonly options: YandexSearchOptions

    constructor(httpClient: HttpClientInterface, options: YandexSearchOptions) {
        super(httpClient)
        this.options = options
    }

    name(): string {
        return "yandex"
    }

    async search(request: SearchRequest): Promise<SearchResponse> {
        const body = buildYandexBody(this.options, request)
        const requestBody = JSON.stringifyJsonElement(body)
        const response = await this.httpClient.request(this.options.baseUrl, "POST", {
            body: requestBody,
            headers: [
                "Content-Type: application/json",
                `Authorization: Api-Key ${this.options.apiKey}`,
            ],
            timeout: this.options.timeout,
            connectTimeout: this.options.connectTimeout,
        })
        const responseBody = await this.readBody(response)
        const statusCode = await response.getStatusCode()
        if (statusCode < 200 || statusCode >= 300) {
            throw yandexRequestError(statusCode, responseBody)
        }
        return parseYandexResponse(responseBody)
    }
}

export function buildYandexBody(options: YandexSearchOptions, request: SearchRequest): jsonx.JsonElement {
    const count = Math.min(100, Math.max(1, request.count !== undefined ? request.count! : 10)).toInt()
    let page: int = 0
    if (request.offset !== undefined) {
        if (request.offset! > 0) {
            page = Math.floor(request.offset! / count).toInt()
        }
    }
    let familyMode = options.familyMode
    if (request.safeSearch !== undefined) {
        familyMode = request.safeSearch! ? YandexFamilyMode.STRICT : YandexFamilyMode.MODERATE
    }
    let searchType = options.searchType
    let l10n = options.l10n
    const localized = yandexLanguageMapping(request.language)
    if (localized !== undefined) {
        searchType = localized!.searchType
        l10n = localized!.l10n
    }

    const query = new jsonx.JsonElement()
    query.setElement("searchType", jsonx.JsonElement.createString(yandexSearchTypeToString(searchType)))
    query.setElement("queryText", jsonx.JsonElement.createString(request.query))
    query.setElement("familyMode", jsonx.JsonElement.createString(yandexFamilyModeToString(familyMode)))
    query.setElement("page", jsonx.JsonElement.createString(page.toString()))

    const groupSpec = new jsonx.JsonElement()
    groupSpec.setElement("groupMode", jsonx.JsonElement.createString("GROUP_MODE_FLAT"))
    groupSpec.setElement("groupsOnPage", jsonx.JsonElement.createString(count.toString()))
    groupSpec.setElement("docsInGroup", jsonx.JsonElement.createString("1"))

    const maxPassages = Math.min(5, Math.max(1, options.maxPassages)).toInt()
    const body = new jsonx.JsonElement()
    body.setElement("query", query)
    body.setElement("groupSpec", groupSpec)
    body.setElement("maxPassages", jsonx.JsonElement.createString(maxPassages.toString()))
    body.setElement("l10n", jsonx.JsonElement.createString(yandexLocalizationToString(l10n)))
    body.setElement("folderId", jsonx.JsonElement.createString(options.folderId))
    body.setElement("responseFormat", jsonx.JsonElement.createString("FORMAT_XML"))
    return body
}

export function parseYandexResponse(body: string): SearchResponse {
    const envelope = JSON.parseJsonElement(body)
    const rawData = readString(envelope, "rawData")
    if (rawData.length === 0) {
        throw new WebSearchError("yandex", "Unexpected response format: no 'rawData' in response envelope")
    }
    let xmlText: string
    try {
        xmlText = Base64.decodeToString(rawData)
    } catch (e) {
        // rawData is not valid Base64 — the envelope itself is malformed.
        const decodeFailure = e as Error
        throw new WebSearchError("yandex", "Invalid Base64 in 'rawData'", undefined, undefined, decodeFailure.message)
    }
    let root: XmlElement
    try {
        root = parseXml(xmlText)
    } catch (e) {
        // Decoded rawData is not a well-formed document.
        const syntax = e as XmlSyntaxError
        throw new WebSearchError("yandex", "rawData does not contain a valid XML document", undefined, undefined, syntax.message)
    }
    if (root.name !== "yandexsearch") {
        throw new WebSearchError("yandex", `Unexpected XML root element '${root.name}'`)
    }
    return parseYandexResults(root)
}

function parseYandexResults(root: XmlElement): SearchResponse {
    const response = new SearchResponse()
    response.provider = "yandex"
    const errors = root.descendants("error")
    if (errors.length > 0) {
        const error = errors[0]
        const code = error.attribute("code")
        if (code === YANDEX_NO_RESULTS_CODE) {
            // Yandex reports "nothing found" as error code 15: an empty page,
            // not a failure.
            return response
        }
        const detail = error.textContent()
        throw new WebSearchError("yandex", `Yandex Search API error ${code}: ${detail}`, undefined, code, detail)
    }
    const groups = root.descendants("group")
    let rank: int = 0
    for (let i: int = 0; i < groups.length; i++) {
        const docs = groups[i].childrenNamed("doc")
        for (let j: int = 0; j < docs.length; j++) {
            const result = yandexResultFromDoc(docs[j], rank)
            if (result !== undefined) {
                response.results.push(result)
                rank++
            }
        }
    }
    return response
}

function yandexResultFromDoc(doc: XmlElement, rank: int): SearchResult | undefined {
    const urlElement = doc.firstChild("url")
    if (urlElement === undefined) {
        return undefined
    }
    const titleElement = doc.firstChild("title")
    if (titleElement === undefined) {
        return undefined
    }
    const result = new SearchResult()
    result.rank = rank
    result.url = urlElement.textContent()
    // Recursive textContent flattens Yandex' inline <hlword> highlight markup.
    result.title = titleElement.textContent()
    const passages = doc.firstChild("passages")
    if (passages !== undefined) {
        const first = passages.firstChild("passage")
        if (first !== undefined) {
            result.snippet = first.textContent()
        }
    }
    if (result.snippet.length === 0) {
        const headline = doc.firstChild("headline")
        if (headline !== undefined) {
            result.snippet = headline.textContent()
        }
    }
    const domain = doc.firstChild("domain")
    if (domain !== undefined) {
        result.domain = domain.textContent()
    }
    return result
}

class YandexLanguageMapping {
    searchType: YandexSearchType = YandexSearchType.COM
    l10n: YandexLocalization = YandexLocalization.EN
}

function yandexLanguageMapping(language: string | undefined): YandexLanguageMapping | undefined {
    if (language === undefined) {
        return undefined
    }
    const mapping = new YandexLanguageMapping()
    if (language === "ru") {
        mapping.searchType = YandexSearchType.RU
        mapping.l10n = YandexLocalization.RU
        return mapping
    }
    if (language === "uk") {
        mapping.searchType = YandexSearchType.RU
        mapping.l10n = YandexLocalization.UK
        return mapping
    }
    if (language === "be") {
        mapping.searchType = YandexSearchType.BE
        mapping.l10n = YandexLocalization.BE
        return mapping
    }
    if (language === "kk") {
        mapping.searchType = YandexSearchType.KK
        mapping.l10n = YandexLocalization.KK
        return mapping
    }
    if (language === "tr") {
        mapping.searchType = YandexSearchType.TR
        mapping.l10n = YandexLocalization.TR
        return mapping
    }
    if (language === "en") {
        mapping.searchType = YandexSearchType.COM
        mapping.l10n = YandexLocalization.EN
        return mapping
    }
    return undefined
}

export function yandexRequestError(statusCode: int, body: string): WebSearchError {
    let message = `HTTP ${statusCode}`
    if (statusCode === 400) {
        message = "Yandex Search API rejected the request (invalid query or parameters)"
    } else if (statusCode === 401 || statusCode === 403) {
        message = "Yandex Search API authentication failed (check API key and folder id)"
    } else if (statusCode === 429) {
        message = "Yandex Search API rate limit exceeded"
    }
    const detail = body.length > ERROR_DETAIL_MAX ? body.substring(0, ERROR_DETAIL_MAX) : body
    return new WebSearchError("yandex", message, statusCode, undefined, detail)
}
