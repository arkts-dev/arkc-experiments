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

import { Assert } from "@koalaui/harness"
import { HttpClient, HttpResponse, RequestOptions } from "arktsx.http-client"
import { ByteStream, DataBuffer, DirectBuffer, StringReader, encodeStringToDirectBuffer } from "arktsx.io"
import {
    AestheticProfileId,
    getAestheticProfile,
    JudgedScreen,
    VisionJudge,
    VisionJudgeConfig
} from "arktsx.aesthetics"

class Reply implements ByteStream {
    private text: string

    constructor(text: string) {
        this.text = text
    }

    async read(buffer: DataBuffer, offset: int): Promise<int> {
        if (this.text.length === 0) return 0
        const bytes = new DirectBuffer(256)
        const size = encodeStringToDirectBuffer(this.text, bytes)
        buffer.copyFrom(bytes, 0, offset, size)
        bytes.close()
        this.text = ""
        return size
    }

    async write(buffer: DataBuffer, offset: int, count: int): Promise<int> {
        throw new Error("Read-only fixture")
    }

    async close(): Promise<void> {}
}

// Exercise request serialization and the order bias check without a provider.
class LocalJudgeClient extends HttpClient {
    requests: int = 0

    override async request(url: string, method: string = "GET", options?: RequestOptions): Promise<HttpResponse> {
        Assert.equal(url, "fixture://judge")
        Assert.equal(method, "POST")
        const body = options?.body as string
        const first = body.indexOf("base64,YQ==")
        const second = body.indexOf("base64,Yg==")
        Assert.isTrue(first >= 0)
        let content = '{"axes":{"alignment":5},"findings":[],"summary":"aligned"}'
        if (this.requests > 0) {
            Assert.isTrue(second >= 0)
            Assert.equal(first < second, this.requests === 1)
            content = first < second ? '{"winner":"a"}' : '{"winner":"b"}'
        }
        this.requests++
        const reply = '{"choices":[{"message":{"content":' + JSON.stringify(content) + '}}]}'
        return {
            reader: new StringReader(new Reply(reply)),
            getStatusCode(): Promise<int> { return Promise.resolve(200) }
        } as HttpResponse
    }
}

export async function main(): Promise<void> {
    const config = new VisionJudgeConfig()
    config.endpoint = "fixture://judge"
    config.model = "fixture"
    const client = new LocalJudgeClient()
    const judge = new VisionJudge(client, config)
    try {
        const profile = getAestheticProfile(AestheticProfileId.US)
        const a = new JudgedScreen("first", "YQ==", ["card-1"], "a single card")
        const b = new JudgedScreen("second", "Yg==", [], "another card")
        const verdict = await judge.judge(a, profile)
        Assert.isTrue(verdict.axes.size > 0)
        Assert.equal(verdict.axes.get("alignment"), 1.0)
        const preference = await judge.compareBothOrders(a, b, profile)
        Assert.equal(preference.winner, "a")
        Assert.equal(client.requests, 3)
    } finally {
        judge.shutdown()
        client.shutdown()
    }
}
