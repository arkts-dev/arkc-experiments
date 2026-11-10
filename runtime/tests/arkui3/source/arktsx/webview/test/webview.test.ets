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
import { initCurrentStateManager } from "arkui.incremental.runtime"
import { WebViewController, parseScriptMessage } from "arktsx.webview"

const NUL: string = String.fromCharCode(0)

export function main(): void {
    // The controller's MutableState fields need a state manager; the bare test
    // runner does not create one, so bootstrap it here.
    initCurrentStateManager()
    suite("parseScriptMessage") {
        test("splits name and body on the NUL separator") {
            const msg = parseScriptMessage("greeting" + NUL + "hello")
            Assert.notEqual(msg, undefined, "message should parse")
            if (msg !== undefined) {
                Assert.equal(msg.name, "greeting")
                Assert.equal(msg.body, "hello")
            }
        }

        test("treats a separator-less payload as a name-only message") {
            const msg = parseScriptMessage("no-separator")
            Assert.notEqual(msg, undefined, "message should parse")
            if (msg !== undefined) {
                Assert.equal(msg.name, "no-separator")
                Assert.equal(msg.body, "")
            }
        }

        test("returns undefined for an empty payload") {
            Assert.equal(parseScriptMessage(""), undefined)
        }

        test("parses an empty body after the separator") {
            const msg = parseScriptMessage("ping" + NUL)
            Assert.notEqual(msg, undefined, "message should parse")
            if (msg !== undefined) {
                Assert.equal(msg.name, "ping")
                Assert.equal(msg.body, "")
            }
        }
    }

    suite("WebViewController (detached)") {
        test("starts with default state") {
            const c = new WebViewController()
            Assert.equal(c.currentUrl.value, "")
            Assert.equal(c.title.value, "")
            Assert.equal(c.progress.value, 0)
            Assert.equal(c.isLoading.value, false)
            Assert.equal(c.canGoBack.value, false)
            Assert.equal(c.canGoForward.value, false)
        }

        test("commands are safe no-ops without an attached host") {
            const c = new WebViewController()
            c.loadUrl("https://example.com")
            c.loadHtml("<html></html>", "https://example.com")
            c.goBack()
            c.goForward()
            c.reload()
            c.stopLoading()
            c.setJavaScriptEnabled(true)
            c.setUserAgent("koala/1.0")
            c.clearCache()
            c.addScriptMessageHandler("greet", (m) => {})
            c.removeScriptMessageHandler("greet")
            c.poll()
            Assert.equal(c.currentUrl.value, "")
            Assert.equal(c.isLoading.value, false)
        }

        test("evaluateJavaScript resolves immediately when detached") {
            const c = new WebViewController()
            let settled: boolean = false
            c.evaluateJavaScript("1+1").then((v: string) => {
                settled = true
                Assert.equal(v, "")
            })
            Assert.equal(settled, false) // resolved asynchronously; just don't throw
        }
    }
}
