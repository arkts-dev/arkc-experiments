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

import { HttpClientInterface } from 'arktsx.http-client'
import { DirectBuffer, base64DecodeToBuffer } from 'arktsx.io'
import {
    MediaGenerationClient,
    MediaGenerationOptions,
    ImageGenerationRequest,
    MediaResult,
} from './media-client'

function decodeBase64ToDirectBuffer(base64: string): DirectBuffer {
    const data = base64DecodeToBuffer(base64)
    const result = new DirectBuffer(data.length())
    result.copyFrom(data, 0, 0, data.length())
    data.close()
    return result
}

/**
 * OpenAI-compatible image generation client (GLM, OpenAI, OpenRouter).
 */
export class ImageGenerationClient extends MediaGenerationClient {
    constructor(httpClient: HttpClientInterface, options: MediaGenerationOptions) {
        super(httpClient, options)
    }

    async generateImage(request: ImageGenerationRequest): Promise<MediaResult> {
        const body = new jsonx.JsonElement()
        body.setElement("model", jsonx.JsonElement.createString(this.options.model))
        body.setElement("prompt", jsonx.JsonElement.createString(request.prompt))
        if (request.size.length > 0) {
            body.setElement("size", jsonx.JsonElement.createString(request.size))
        }
        if (request.quality.length > 0) {
            body.setElement("quality", jsonx.JsonElement.createString(request.quality))
        }
        if (request.n > 1) {
            body.setElement("n", jsonx.JsonElement.createInteger(request.n))
        }
        if (request.responseFormat.length > 0) {
            body.setElement("response_format", jsonx.JsonElement.createString(request.responseFormat))
        }

        const root = await this.requestJson(this.options.apiUrl, body)

        const result = new MediaResult()
        result.status = "completed"
        result.model = this.options.model

        const dataElem = root.tryGetElement("data")
        if (dataElem === undefined || dataElem.jsonType !== jsonx.JsonType.JsonArray) {
            throw new Error("Error: Unexpected image generation response format")
        }
        const dataArray = dataElem.asArray()
        if (dataArray.length === 0) {
            throw new Error("Error: No image data in response")
        }
        const first = dataArray[0]
        if (first.jsonType !== jsonx.JsonType.JsonObject) {
            throw new Error("Error: Invalid image data format")
        }
        const urlElem = first.tryGetElement("url")
        if (urlElem !== undefined && urlElem.jsonType === jsonx.JsonType.JsonString) {
            result.url = urlElem.asString()
        }
        const b64Elem = first.tryGetElement("b64_json")
        if (b64Elem !== undefined && b64Elem.jsonType === jsonx.JsonType.JsonString) {
            result.data = decodeBase64ToDirectBuffer(b64Elem.asString())
        }
        // Signed provider URLs carry a bearer-ish token in the query string — log presence, not the URL.
        console.log(`[ImageGen] model=${this.options.model} url=${result.url.length > 0 ? "yes" : "no"} b64=${result.data !== undefined ? "yes" : "no"}`)
        return result
    }
}
