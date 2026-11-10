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

import { HttpClientInterface, RequestOptions } from 'arktsx.http-client'
import { DirectBuffer, Dispatcher, PipeWaiter, base64DecodeToBuffer } from 'arktsx.io'
import {
    MediaGenerationClient,
    MediaGenerationOptions,
    ImageGenerationRequest,
    MediaResult,
} from './media-client'

const MAX_POLLS = 60
const OPERATIONS_URL = "https://llm.api.cloud.yandex.net/operations"
const POLL_BASE_DELAY_MS = 500
const POLL_MAX_DELAY_MS = 2000

// Linear backoff between polls: 500ms → 2s. Image generation is slow and
// async, so polling at full rate would hammer the operations endpoint.
function pollDelayMs(attempt: int): int {
    const delay = attempt * POLL_BASE_DELAY_MS
    if (delay > POLL_MAX_DELAY_MS) {
        return POLL_MAX_DELAY_MS
    }
    return delay
}

function decodeBase64ToDirectBuffer(base64: string): DirectBuffer {
    const data = base64DecodeToBuffer(base64)
    const result = new DirectBuffer(data.length())
    result.copyFrom(data, 0, 0, data.length())
    data.close()
    return result
}

/**
 * YandexART image generation client (async: submit → poll the operation until
 * `done`, then decode the base64 JPEG from `response.image`).
 */
export class YandexArtClient extends MediaGenerationClient {
    private pollDispatcher?: Dispatcher = undefined

    constructor(httpClient: HttpClientInterface, options: MediaGenerationOptions) {
        super(httpClient, options)
        this.options.authScheme = "Api-Key"
    }

    shutdown(): void {
        if (this.pollDispatcher !== undefined) {
            this.pollDispatcher!.shutdown()
            this.pollDispatcher = undefined
        }
        super.shutdown()
    }

    private ensurePollDispatcher(): Dispatcher {
        if (this.pollDispatcher === undefined) {
            const waiter = PipeWaiter.create()
            if (waiter === undefined) {
                throw new Error("Error: failed to create poll waiter")
            }
            this.pollDispatcher = new Dispatcher(waiter, undefined, undefined)
        }
        return this.pollDispatcher!
    }

    async generateImage(request: ImageGenerationRequest): Promise<MediaResult> {
        this.checkShutdown()
        const modelUri = `art://${this.options.folderId}/${this.options.model}/latest`

        const message = new jsonx.JsonElement()
        // `weight` is a double in the protobuf (JSON number), not a string —
        // sending "1" as a string makes the API reject the body with 400.
        message.setElement("weight", jsonx.JsonElement.createDouble(1.0))
        message.setElement("text", jsonx.JsonElement.createString(request.prompt))

        const aspectRatio = new jsonx.JsonElement()
        aspectRatio.setElement("widthRatio", jsonx.JsonElement.createString("1"))
        aspectRatio.setElement("heightRatio", jsonx.JsonElement.createString("1"))

        const generationOptions = new jsonx.JsonElement()
        generationOptions.setElement("aspectRatio", aspectRatio)

        const body = new jsonx.JsonElement()
        body.setElement("modelUri", jsonx.JsonElement.createString(modelUri))
        body.setElement("messages", jsonx.JsonElement.createArray([message]))
        body.setElement("generationOptions", generationOptions)

        const submit = await this.requestJson(this.options.apiUrl, body)
        const idElem = submit.tryGetElement("id")
        if (idElem === undefined) {
            throw new Error("Error: no operation id in YandexART response")
        }
        if (idElem.jsonType !== jsonx.JsonType.JsonString) {
            throw new Error("Error: operation id is not a string")
        }
        const operationId = idElem.asString()

        const pollUrl = `${OPERATIONS_URL}/${operationId}`
        for (let i = 0; i < MAX_POLLS; i++) {
            if (this.cancellationRequested) {
                throw new Error("Request cancelled")
            }
            if (i > 0) {
                await this.ensurePollDispatcher().delay(pollDelayMs(i))
            }
            const options: RequestOptions = {
                headers: [`Authorization: ${this.options.authScheme} ${this.options.apiKey}`],
                timeout: this.options.timeout,
                connectTimeout: this.options.connectTimeout
            }
            const response = await this.httpClient.request(pollUrl, "GET", options)
            const root = await this.readJsonResponse(response)
            const done = root.tryGetElement("done")
            if (done !== undefined && done.jsonType === jsonx.JsonType.JsonTrue) {
                return this.buildResult(root)
            }
        }
        throw new Error("Error: YandexART generation timed out")
    }

    private buildResult(root: jsonx.JsonElement): MediaResult {
        const result = new MediaResult()
        result.status = "completed"
        result.model = this.options.model
        // Moderation/rejection surfaces as an `error` on the finished operation
        // (e.g. "I cannot generate this image"). Surface it instead of silently
        // returning an empty result.
        const error = root.tryGetElement("error")
        if (error !== undefined && error.jsonType === jsonx.JsonType.JsonObject) {
            const message = error.tryGetElement("message")
            if (message !== undefined && message.jsonType === jsonx.JsonType.JsonString) {
                throw new Error(`YandexART: ${message.asString()}`)
            }
        }
        const response = root.tryGetElement("response")
        if (response !== undefined) {
            if (response.jsonType === jsonx.JsonType.JsonObject) {
                const image = response.tryGetElement("image")
                if (image !== undefined) {
                    if (image.jsonType === jsonx.JsonType.JsonString) {
                        result.data = decodeBase64ToDirectBuffer(image.asString())
                        result.mimeType = "image/jpeg"
                    }
                }
            }
        }
        return result
    }
}
