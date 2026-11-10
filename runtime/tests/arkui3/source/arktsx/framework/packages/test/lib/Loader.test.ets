/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

import { Assert, Async } from "@koalaui/harness"
import { DataLoader } from "arktsx.ui/utils/loader"

export async function testLoader(): Promise<void> {
    await Async.suite("DataLoader", async () => {
        await Async.test("Load binary data from local server", async () => {
            const url = "http://127.0.0.1:4000/resources/test.bin"

            const data = await DataLoader.load(url)
            Assert.isDefined(data)
            Assert.isTrue(data.size > 0)

            const bytes = new Uint8Array(data.bytes(0, data.size))
            Assert.equal(bytes[0], 0x01)
            Assert.equal(bytes[1], 0x02)
            Assert.equal(bytes[2], 0x03)
            Assert.equal(bytes[3], 0x04)
        })

        await Async.test("Load image data from local server", async () => {
            const url = "http://127.0.0.1:4000/resources/test.png"

            const data = await DataLoader.load(url)
            Assert.isDefined(data)
            Assert.isTrue(data.size > 0)

            const bytes = new Uint8Array(data.bytes(0, data.size))
            // Check PNG signature
            Assert.equal(bytes[0], 0x89)
            Assert.equal(bytes[1], 0x50)
            Assert.equal(bytes[2], 0x4e)
            Assert.equal(bytes[3], 0x47)
        })

        await Async.test("Load binary data via HTTP 301 redirect", async () => {
            const url = "http://127.0.0.1:4000/resources/redirect301/test.bin"

            const data = await DataLoader.load(url)
            Assert.isDefined(data)
            Assert.isTrue(data.size > 0)

            const bytes = new Uint8Array(data.bytes(0, data.size))
            Assert.equal(bytes[0], 0x01)
            Assert.equal(bytes[1], 0x02)
            Assert.equal(bytes[2], 0x03)
            Assert.equal(bytes[3], 0x04)
        })

        await Async.test("Load image data from file URL", async () => {
            const url = "file://test/resources/1x1.png"

            const data = await DataLoader.load(url)
            Assert.isDefined(data)
            Assert.isTrue(data.size > 0)

            const bytes = new Uint8Array(data.bytes(0, data.size))
            // Check PNG signature
            Assert.equal(bytes[0], 0x89)
            Assert.equal(bytes[1], 0x50)
            Assert.equal(bytes[2], 0x4e)
            Assert.equal(bytes[3], 0x47)
        })
    })
}
