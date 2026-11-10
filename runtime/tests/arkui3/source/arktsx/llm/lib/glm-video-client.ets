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
import {
    MediaGenerationClient,
    MediaGenerationOptions,
    VideoGenerationRequest,
    MediaResult,
} from './media-client'

// GLM/Zhipu video generation (CogVideoX) is async: submit to
// /videos/generations, then poll /async-result/{id} until task_status is
// SUCCESS/FAIL; the MP4 URL is at video_result[0].url.
const SUBMIT_PATH_SUFFIX = "/videos/generations"
const POLL_PATH = "/async-result"

export class GlmVideoClient extends MediaGenerationClient {
    constructor(httpClient: HttpClientInterface, options: MediaGenerationOptions) {
        super(httpClient, options)
    }

    async generateVideo(request: VideoGenerationRequest): Promise<MediaResult> {
        this.checkShutdown()
        const body = new jsonx.JsonElement()
        body.setElement("model", jsonx.JsonElement.createString(this.options.model))
        body.setElement("prompt", jsonx.JsonElement.createString(request.prompt))
        if (request.size.length > 0) {
            body.setElement("size", jsonx.JsonElement.createString(request.size))
        }
        if (request.lengthSeconds > 0) {
            body.setElement("duration", jsonx.JsonElement.createInteger(request.lengthSeconds))
        }

        const root = await this.requestJson(this.options.apiUrl, body)
        const id = root.tryGetElement("id")
        if (id === undefined || id.jsonType !== jsonx.JsonType.JsonString) {
            throw new Error("Error: no id in GLM video response")
        }

        const result = new MediaResult()
        result.model = this.options.model
        result.status = "queued"
        result.jobId = id.asString()
        return result
    }

    async pollVideo(jobId: string): Promise<MediaResult> {
        this.checkShutdown()
        const pollUrl = `${this.pollBaseUrl()}/${jobId}`
        const options: RequestOptions = {
            headers: [`Authorization: ${this.options.authScheme} ${this.options.apiKey}`],
            timeout: this.options.timeout,
            connectTimeout: this.options.connectTimeout
        }
        const response = await this.httpClient.request(pollUrl, "GET", options)
        const root = await this.readJsonResponse(response)

        const result = new MediaResult()
        result.model = this.options.model
        result.jobId = jobId

        const taskStatus = root.tryGetElement("task_status")
        const status = (taskStatus !== undefined && taskStatus.jsonType === jsonx.JsonType.JsonString)
            ? taskStatus.asString() : ""
        if (status === "SUCCESS") {
            result.status = "completed"
            result.url = extractGlmVideoUrl(root)
        } else if (status === "FAIL") {
            result.status = "failed"
        } else {
            result.status = "in_progress"
        }
        return result
    }

    /** Derives the async-result base URL by swapping the submit path suffix for the poll path. */
    private pollBaseUrl(): string {
        const url = this.options.apiUrl
        if (url.endsWith(SUBMIT_PATH_SUFFIX)) {
            return url.substring(0, url.length - SUBMIT_PATH_SUFFIX.length) + POLL_PATH
        }
        return url + POLL_PATH
    }
}

function extractGlmVideoUrl(root: jsonx.JsonElement): string {
    const videoResult = root.tryGetElement("video_result")
    if (videoResult === undefined || videoResult.jsonType !== jsonx.JsonType.JsonArray) {
        return ""
    }
    const arr = videoResult.asArray()
    if (arr.length === 0 || arr[0].jsonType !== jsonx.JsonType.JsonObject) {
        return ""
    }
    const url = arr[0].tryGetElement("url")
    if (url !== undefined && url.jsonType === jsonx.JsonType.JsonString) {
        return url.asString()
    }
    return ""
}
