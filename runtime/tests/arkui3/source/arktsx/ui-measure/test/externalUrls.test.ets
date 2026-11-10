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

import { Assert, suite, test } from "@koalaui/harness"
import { Libc } from "arktsx.libc"
import { collectExternalComponentIds, isExternalUrl } from "../lib/externalUrls"

function sorted(ids: string[]): string[] {
    const copy = ids.slice()
    copy.sort()
    return copy
}

export function main(): void {
    // First entry in discovery order. Loading the Libc native module registers
    // it as InteropNativeModule; later suites build DirectBuffers before any
    // Libc call, and without this the runtime tries to load the nonexistent
    // libInteropNativeModule.so.
    Libc.initCrashHandlers()
    suite("External URL detection") {
        test("http and https are external; local and empty are not") {
            Assert.isTrue(isExternalUrl("https://example.com/a.png"))
            Assert.isTrue(isExternalUrl("http://example.com/a.png"))
            Assert.isFalse(isExternalUrl("resources/a.png"))
            Assert.isFalse(isExternalUrl("/tiles/{z}/{x}/{y}.png"))
            Assert.isFalse(isExternalUrl(""))
        }
        test("external image/video/web/map urls are collected, local ones are not") {
            const messages = [
                `{"version":"v0.9","updateComponents":{"surfaceId":"demo","components":[
                    {"id":"imgExt","component":"Image","url":"https://example.com/a.png"},
                    {"id":"imgLocal","component":"Image","url":"resources/a.png"},
                    {"id":"video","component":"Video","url":"https://nexus/bunny.mp4"},
                    {"id":"web","component":"Web","src":"https://example.com"},
                    {"id":"map","component":"Map","tileServer":"https://tile.example/{z}/{x}/{y}.png"}
                ]}}`
            ]
            Assert.deepEqual(
                sorted(collectExternalComponentIds(messages)),
                ["imgExt", "map", "video", "web"])
        }
        test("catalogId on createSurface is not a loaded resource") {
            const messages = [
                `{"version":"v0.9","createSurface":{"surfaceId":"demo","catalogId":"https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json"}}`
            ]
            Assert.equal(collectExternalComponentIds(messages).length, 0)
        }
        test("Map components are external even without an absolute URL") {
            const messages = [
                `{"version":"v0.9","updateComponents":{"surfaceId":"demo","components":[
                    {"id":"map1","component":"Map","center":[0,0],"zoom":12}
                ]}}`
            ]
            Assert.deepEqual(collectExternalComponentIds(messages), ["map1"])
        }
        test("duplicate ids across messages are de-duplicated") {
            const messages = [
                `{"version":"v0.9","updateComponents":{"surfaceId":"demo","components":[
                    {"id":"imgExt","component":"Image","url":"https://example.com/a.png"}
                ]}}`,
                `{"version":"v0.9","updateComponents":{"surfaceId":"demo","components":[
                    {"id":"imgExt","component":"Image","url":"https://example.com/b.png"}
                ]}}`
            ]
            Assert.deepEqual(collectExternalComponentIds(messages), ["imgExt"])
        }
    }
}
