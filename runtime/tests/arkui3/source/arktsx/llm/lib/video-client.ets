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
import {
    MediaGenerationClient,
    MediaGenerationOptions,
    VideoGenerationRequest,
    MediaResult,
} from './media-client'

/**
 * Video generation client with an async poll loop.
 * NOTE: video endpoints and models are TO VERIFY — no provider is confirmed yet.
 */
export class VideoGenerationClient extends MediaGenerationClient {
    constructor(httpClient: HttpClientInterface, options: MediaGenerationOptions) {
        super(httpClient, options)
    }

    async generateVideo(request: VideoGenerationRequest): Promise<MediaResult> {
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

        const result = new MediaResult()
        result.model = this.options.model
        result.status = "queued"
        result.jobId = extractJobId(root)
        return result
    }

    async pollVideo(jobId: string): Promise<MediaResult> {
        this.checkShutdown()
        // TO VERIFY: poll URL construction is provider-specific and unconfirmed.
        const pollEndpoint = `${this.options.apiUrl}/${jobId}`
        const options = this.createRequestOptions("", false)
        const response = await this.httpClient.request(pollEndpoint, "GET", options)
        const reader = response.reader
        const chunks: string[] = []
        while (true) {
            if (this.cancellationRequested) {
                throw new Error("Request cancelled")
            }
            const chunk = await reader.read()
            if (chunk === undefined) break
            chunks.push(chunk)
        }
        await reader.close()
        const responseBody = chunks.join("")
        const statusCode = await response.getStatusCode()
        if (statusCode < 200 || statusCode >= 300) {
            throw new Error(`Error: HTTP ${statusCode}`)
        }
        const root = JSON.parseJsonElement(responseBody)

        const result = new MediaResult()
        result.model = this.options.model
        result.jobId = jobId
        result.status = extractStatus(root)
        if (result.status === "completed") {
            result.url = extractUrl(root)
        }
        return result
    }
}

function firstStringField(root: jsonx.JsonElement, fields: string[]): string {
    for (let i = 0; i < fields.length; i++) {
        const elem = root.tryGetElement(fields[i])
        if (elem !== undefined && elem.jsonType === jsonx.JsonType.JsonString) {
            return elem.asString()
        }
    }
    return ""
}

function extractJobId(root: jsonx.JsonElement): string {
    return firstStringField(root, ["id", "task_id", "job_id"])
}

function extractUrl(root: jsonx.JsonElement): string {
    return firstStringField(root, ["url", "video_url", "output_url"])
}

function extractStatus(root: jsonx.JsonElement): string {
    const status = firstStringField(root, ["status", "state"])
    if (status === "completed" || status === "succeeded" || status === "success" || status === "done") {
        return "completed"
    } else if (status === "failed" || status === "error" || status === "cancelled") {
        return "failed"
    }
    return "in_progress"
}
