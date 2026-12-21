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

import { Assert, Async } from "@koalaui/harness"
import {
    BoundsMode,
    SelectorRect,
    NodeSummary,
    SelectorFilter,
    SelectorKind,
    flattenDump,
    matchNode,
    parseSelector,
    queryDump,
    queryResultJson,
    runQueryDump,
    selectorFromJson,
    selectorToJson,
} from "../../../../lib/testing/selectors"

// Synthetic schema-v1 dump exercising every quirk flattenDump must absorb:
// disabled suffix on type, text falling back to hint, testId, nesting.
const FIXTURE: string = `{
  "id": "n_1",
  "type": "Component",
  "visible": false,
  "clickable": false,
  "focusable": false,
  "bounds": { "x": 0, "y": 0, "width": 0, "height": 0 },
  "schemaVersion": 1,
  "children": [
    {
      "id": "n_2",
      "type": "button",
      "visible": true,
      "clickable": true,
      "focusable": true,
      "bounds": { "x": 10, "y": 10, "width": 100, "height": 50 },
      "text": "Save",
      "testId": "save-btn"
    },
    {
      "id": "n_4",
      "type": "button (disabled)",
      "visible": true,
      "clickable": false,
      "focusable": false,
      "bounds": { "x": 10, "y": 70, "width": 100, "height": 50 },
      "text": "Delete",
      "testId": "del-btn"
    },
    {
      "id": "n_5",
      "type": "text",
      "visible": true,
      "clickable": false,
      "focusable": false,
      "bounds": { "x": 10, "y": 130, "width": 200, "height": 20 },
      "hint": "hint-only text"
    }
  ]
}`

function findSummary(nodes: NodeSummary[], testId: string): NodeSummary | undefined {
    for (let i: int = 0; i < nodes.length; i++) {
        if (nodes[i].testId === testId) {
            return nodes[i]
        }
    }
    return undefined
}

function throws(fn: () => void): boolean {
    try {
        fn()
        return false
    } catch (_) {
        return true
    }
}

export async function testSelectors(): Promise<void> {
    await Async.suite("Selectors", async () => {
        await Async.test("flattenDump normalizes dump quirks", async () => {
            const nodes = flattenDump(FIXTURE)
            Assert.isTrue(nodes.length === 4, `expected 4 nodes, got ${nodes.length}`)

            const save = findSummary(nodes, "save-btn")
            Assert.isTrue(save !== undefined, "save-btn should be present")
            if (save !== undefined) {
                Assert.equal(save.type, "button")
                Assert.equal(save.text, "Save")
                Assert.isTrue(save.enabled, "save button should be enabled")
                Assert.isTrue(save.clickable, "save button should be clickable")
                Assert.equal(save.bounds.width, 100)
                Assert.equal(save.path.length, 1)
                Assert.equal(save.path[0], 0)
            }

            const del = findSummary(nodes, "del-btn")
            Assert.isTrue(del !== undefined, "del-btn should be present")
            if (del !== undefined) {
                Assert.equal(del.type, "button", "disabled suffix should be stripped from type")
                Assert.isTrue(!del.enabled, "disabled suffix should surface as enabled=false")
                Assert.equal(del.path[0], 1)
            }

            let hinted: NodeSummary | undefined = undefined
            for (let i: int = 0; i < nodes.length; i++) {
                if (nodes[i].text === "hint-only text") {
                    hinted = nodes[i]
                }
            }
            Assert.isTrue(hinted !== undefined, "text should fall back to hint")
        })

        await Async.test("flattenDump refuses mismatched schema versions", async () => {
            const noVersion = FIXTURE.replace(`  "schemaVersion": 1,\n`, "")
            Assert.isTrue(throws(() => { flattenDump(noVersion) }), "dump without schemaVersion must be refused")
            const wrongVersion = FIXTURE.replace(`"schemaVersion": 1`, `"schemaVersion": 99`)
            Assert.isTrue(throws(() => { flattenDump(wrongVersion) }), "dump with future schemaVersion must be refused")
        })

        await Async.test("matchNode covers every selector kind", async () => {
            const nodes = flattenDump(FIXTURE)
            const save = findSummary(nodes, "save-btn")!
            const del = findSummary(nodes, "del-btn")!

            const byTestId: SelectorFilter = { kind: SelectorKind.TestId, value: "save-btn" }
            Assert.isTrue(matchNode(byTestId, save))

            const byRole: SelectorFilter = { kind: SelectorKind.Role, value: "button" }
            Assert.isTrue(matchNode(byRole, save), "role matches normalized type")
            Assert.isTrue(matchNode(byRole, del), "role matches through disabled suffix")

            const byText: SelectorFilter = { kind: SelectorKind.Text, value: "av" }
            Assert.isTrue(matchNode(byText, save), "text matches as substring by default")
            Assert.isTrue(!matchNode(byText, del), "substring match does not hit other nodes")
            Assert.isTrue(!matchNode({ kind: SelectorKind.Text, value: "sav" }, save),
                "substring match is case-sensitive")

            const byExactText: SelectorFilter = { kind: SelectorKind.Text, value: "Save", exact: true }
            Assert.isTrue(matchNode(byExactText, save))
            const wrongCase: SelectorFilter = { kind: SelectorKind.Text, value: "sav", exact: true }
            Assert.isTrue(!matchNode(wrongCase, save), "exact match is case-sensitive")

            const rect: SelectorRect = { x: 0, y: 0, width: 200, height: 200 }
            const contains: SelectorFilter = {
                kind: SelectorKind.Bounds,
                rect: rect,
                boundsMode: BoundsMode.Contains,
            }
            Assert.isTrue(matchNode(contains, save))
            const tight: SelectorFilter = {
                kind: SelectorKind.Bounds,
                rect: { x: 30, y: 20, width: 100, height: 100 },
            }
            Assert.isTrue(!matchNode(tight, save), "save is not contained in the shifted rect")
            const center: SelectorFilter = {
                kind: SelectorKind.Bounds,
                rect: { x: 50, y: 25, width: 10, height: 10 },
                boundsMode: BoundsMode.Center,
            }
            Assert.isTrue(matchNode(center, save), "save center (60,35) falls inside the small rect")
            const intersects: SelectorFilter = {
                kind: SelectorKind.Bounds,
                rect: { x: 100, y: 10, width: 50, height: 50 },
                boundsMode: BoundsMode.Intersects,
            }
            Assert.isTrue(matchNode(intersects, save), "rect touching save's right edge intersects")

            const and: SelectorFilter = {
                kind: SelectorKind.And,
                children: [
                    { kind: SelectorKind.Role, value: "button" },
                    { kind: SelectorKind.Text, value: "Delete" },
                ],
            }
            Assert.isTrue(matchNode(and, del))
            Assert.isTrue(!matchNode(and, save))

            const or: SelectorFilter = {
                kind: SelectorKind.Or,
                children: [
                    { kind: SelectorKind.TestId, value: "save-btn" },
                    { kind: SelectorKind.TestId, value: "del-btn" },
                ],
            }
            Assert.isTrue(matchNode(or, save))
            Assert.isTrue(matchNode(or, del))

            const not: SelectorFilter = {
                kind: SelectorKind.Not,
                children: [{ kind: SelectorKind.TestId, value: "save-btn" }],
            }
            Assert.isTrue(matchNode(not, del))
            Assert.isTrue(!matchNode(not, save))
        })

        await Async.test("queryDump returns matches in document order", async () => {
            const buttons = queryDump(FIXTURE, { kind: SelectorKind.Role, value: "button" })
            Assert.equal(buttons.length, 2)
            Assert.equal(buttons[0].testId, "save-btn")
            Assert.equal(buttons[1].testId, "del-btn")

            const missing = queryDump(FIXTURE, { kind: SelectorKind.TestId, value: "nope" })
            Assert.equal(missing.length, 0)
        })

        await Async.test("selector wire round trip preserves the filter", async () => {
            const original: SelectorFilter = {
                kind: SelectorKind.And,
                children: [
                    { kind: SelectorKind.TestId, value: "save-btn" },
                    {
                        kind: SelectorKind.Bounds,
                        rect: { x: 1, y: 2, width: 3, height: 4 },
                        boundsMode: BoundsMode.Center,
                    },
                    { kind: SelectorKind.Text, value: "Save", exact: true },
                ],
            }
            const parsed = selectorFromJson(selectorToJson(original))
            Assert.equal(selectorToJson(parsed), selectorToJson(original), "re-serialization must be stable")
            Assert.equal(parsed.kind, SelectorKind.And)
            Assert.isTrue(parsed.children !== undefined && parsed.children!.length === 3)
            if (parsed.children !== undefined) {
                Assert.equal(parsed.children![2].value, "Save")
                Assert.isTrue(parsed.children![2].exact === true)
            }
        })

        await Async.test("queryResultJson reports count and normalized nodes", async () => {
            const result = JSON.parseJsonElement(queryResultJson(FIXTURE, { kind: SelectorKind.Role, value: "button" }))
            Assert.isTrue(result.tryGetElement("schemaVersion") !== undefined)
            Assert.equal(Double.toInt(result.tryGetElement("count")!.asDouble()), 2)
            const nodes = result.tryGetElement("nodes")!
            Assert.isTrue(nodes.jsonType === jsonx.JsonType.JsonArray)
            const arr = nodes.asArray()
            Assert.equal(arr[0].tryGetElement("testId")!.asString(), "save-btn")
            const delElem = arr[1]
            Assert.equal(delElem.tryGetElement("type")!.asString(), "button")
            Assert.isTrue(delElem.tryGetElement("enabled")!.jsonType === jsonx.JsonType.JsonFalse)
        })

        await Async.test("runQueryDump: the pure grasp query core", async () => {
            const params = JSON.parseJsonElement(`{"selector":{"kind":"role","value":"button"},"state":"visible"}`)
            const result = JSON.parseJsonElement(runQueryDump(FIXTURE, params))
            Assert.equal(Double.toInt(result.tryGetElement("count")!.asDouble()), 2)
            Assert.equal(result.tryGetElement("state")!.asString(), "visible", "state is echoed")

            // the fixture root is invisible: attached keeps it, visible drops it
            const rootAttached = JSON.parseJsonElement(runQueryDump(FIXTURE,
                JSON.parseJsonElement(`{"selector":{"kind":"role","value":"Component"}}`)))
            Assert.equal(Double.toInt(rootAttached.tryGetElement("count")!.asDouble()), 1)
            Assert.equal(rootAttached.tryGetElement("state")!.asString(), "attached",
                "the effective state is always echoed")
            const rootVisible = JSON.parseJsonElement(runQueryDump(FIXTURE,
                JSON.parseJsonElement(`{"selector":{"kind":"role","value":"Component"},"state":"visible"}`)))
            Assert.equal(Double.toInt(rootVisible.tryGetElement("count")!.asDouble()), 0,
                "invisible root must be dropped by state=visible")

            Assert.isTrue(throws(() => { runQueryDump(FIXTURE, JSON.parseJsonElement("{}")) }),
                "missing selector must throw")
            Assert.isTrue(throws(() => {
                runQueryDump(FIXTURE, JSON.parseJsonElement(`{"selector":{"kind":"testId","value":"x"},"state":"purple"}`))
            }), "unknown state must throw")
        })

        await Async.test("parseSelector rejects malformed selectors", async () => {
            Assert.isTrue(throws(() => { parseSelector(JSON.parseJsonElement("{}")) }),
                "missing kind must throw")
            Assert.isTrue(throws(() => { selectorFromJson(`{"kind":"nope"}`) }),
                "unknown kind must throw")
            Assert.isTrue(throws(() => { selectorFromJson(`{"kind":"testId"}`) }),
                "testId without value must throw")
            Assert.isTrue(throws(() => { selectorFromJson(`{"kind":"bounds"}`) }),
                "bounds without rect must throw")
            Assert.isTrue(throws(() => { selectorFromJson(`{"kind":"and","children":[]}`) }),
                "and without children must throw")
            Assert.isTrue(throws(() => {
                selectorFromJson(`{"kind":"not","children":[{"kind":"testId","value":"a"},{"kind":"testId","value":"b"}]}`)
            }), "not with two children must throw")
            Assert.isTrue(throws(() => {
                selectorFromJson(`{"kind":"bounds","rect":{"x":0,"y":0,"width":1,"height":1},"boundsMode":"sideways"}`)
            }), "unknown boundsMode must throw")
        })
    })
}
