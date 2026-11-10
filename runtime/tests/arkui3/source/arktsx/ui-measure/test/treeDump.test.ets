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
import { parseTreeDump, TreeDumpError } from "../lib/treeDump"

function assertTreeError(text: string): void {
    let threw = false
    try {
        parseTreeDump(text)
    } catch (e) {
        threw = e instanceof TreeDumpError
    }
    Assert.isTrue(threw)
}

const TREE = `{
    "id": "root", "type": "Column", "visible": true,
    "bounds": {"x": 0, "y": 0, "width": 360, "height": 800},
    "children": [
        {"id": "title", "type": "Text", "text": "Hello", "visible": true,
         "bounds": {"x": 16, "y": 16, "width": 200, "height": 24},
         "backgroundColor": "#FFFFFF", "foregroundColor": "#000000"},
        {"id": "btn", "type": "Button", "visible": true,
         "bounds": {"x": 16, "y": 100, "width": 100, "height": 40}}
    ]
}`

export function main(): void {
    suite("Tree dump parsing") {
        test("a grasp-style tree converts to boxes with translated coordinates") {
            const dump = parseTreeDump(TREE)
            Assert.equal(dump.screenW, 360)
            Assert.equal(dump.screenH, 800)
            Assert.equal(dump.boxes.length, 3)
            const root = dump.boxes[0]
            Assert.equal(root.id, "root")
            Assert.equal(root.kind, "Column")
            Assert.equal(root.x, 0)
            Assert.equal(root.y, 0)
            const title = dump.boxes[1]
            Assert.equal(title.id, "title")
            Assert.equal(title.kind, "Text")
            Assert.equal(title.x, 16)
            Assert.equal(title.y, 16)
            Assert.isTrue(title.hasText)
            Assert.equal(title.text, "Hello")
            Assert.equal(title.foreground, "#000000")
            Assert.equal(title.background, "#FFFFFF")
            const btn = dump.boxes[2]
            Assert.equal(btn.id, "btn")
            Assert.isFalse(btn.hasText)
        }
        test("a dump rooted off-origin translates boxes to the root's frame") {
            const dump = parseTreeDump(`{
                "id": "root", "type": "Column",
                "bounds": {"x": 100, "y": 50, "width": 300, "height": 400},
                "children": [
                    {"id": "c", "type": "Component",
                     "bounds": {"x": 110, "y": 60, "width": 10, "height": 10}}
                ]
            }`)
            Assert.equal(dump.screenW, 300)
            Assert.equal(dump.screenH, 400)
            Assert.equal(dump.boxes.length, 2)
            Assert.equal(dump.boxes[0].x, 0)
            Assert.equal(dump.boxes[1].x, 10)
            Assert.equal(dump.boxes[1].y, 10)
        }
        test("malformed input is a TreeDumpError") {
            assertTreeError("not json")
            assertTreeError(`{"id": "root", "type": "Column"}`)
            assertTreeError(`{"id": "root", "type": "Column", "bounds": {"x": 0}}`)
            assertTreeError(`[1, 2, 3]`)
        }
    }
}
