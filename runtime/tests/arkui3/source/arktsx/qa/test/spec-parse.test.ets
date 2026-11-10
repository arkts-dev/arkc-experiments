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
import {
    QaSpec,
    SpecActionKind,
    SpecExpectKind,
    SpecParseError,
    SpecSetupKind,
    WaitState,
    parseSpec,
    parseSpecActionKind,
    parseSpecExpectKind,
    parseSpecFile,
    parseSpecSetupKind,
    specActionKindToString,
    specExpectKindToString,
    specSetupKindToString,
} from "arktsx.qa"

function parseOrThrow(text: string): QaSpec {
    return parseSpec(text, "inline")
}

function parseShouldFail(text: string, path: string, needle: string): void {
    let caught = ""
    try {
        parseSpec(text, path)
    } catch (e) {
        if (e instanceof SpecParseError) {
            caught = e.message
        } else {
            caught = `WRONG ERROR TYPE: ${(e as Error).message}`
        }
    }
    Assert.isTrue(caught.length > 0, `spec should be rejected: ${needle}`)
    Assert.isTrue(caught.indexOf(path) >= 0, `error should carry the path '${path}': ${caught}`)
    Assert.isTrue(caught.indexOf(needle) >= 0, `error should mention '${needle}': ${caught}`)
}

export function main(): void {
    suite("qa spec parse", () => {
        test("counter fixture parses with full shape", () => {
            const spec = parseSpecFile("fixtures/specs/counter.spec.json")
            Assert.equal(spec.name, "counter")
            Assert.equal(spec.setup.kind, SpecSetupKind.EtsApp)
            Assert.equal(spec.setup.app, "qa-counter")
            Assert.equal(spec.setup.frameWidth ?? 0, 300)
            Assert.equal(spec.setup.frameHeight ?? 0, 200)
            Assert.equal(spec.steps.length, 5)
            Assert.equal(spec.steps[0].expect, SpecExpectKind.ToHaveText)
            Assert.equal(spec.steps[0].value, "Count: 0")
            Assert.equal(spec.steps[1].action, SpecActionKind.Click)
            Assert.equal(spec.steps[1].selector!.value, "inc-button")
            Assert.equal(spec.options.timeoutFrames ?? 0, 30)
        })

        test("text-flow fixture parses type action with value", () => {
            const spec = parseSpecFile("fixtures/specs/text-flow.spec.json")
            Assert.equal(spec.name, "text-flow")
            Assert.equal(spec.setup.app, "qa-text")
            Assert.equal(spec.steps.length, 5)
            Assert.equal(spec.steps[1].action, SpecActionKind.Type)
            Assert.equal(spec.steps[1].value, "hello")
            // type is replace-semantics — the second step retypes in full
            Assert.equal(spec.steps[3].value, "hello world")
        })

        test("step name defaults to the wire kind", () => {
            const spec = parseOrThrow(
                '{"name":"n","setup":{"kind":"ets-app","app":"a"},"steps":[{"action":"press","key":13}]}')
            Assert.equal(spec.steps[0].name, "press")
        })

        test("wait state parses to the enum", () => {
            const spec = parseOrThrow(
                '{"name":"n","setup":{"kind":"ets-app","app":"a"},"steps":[' +
                '{"action":"wait","selector":{"kind":"testId","value":"x"},"waitState":"hidden","timeoutFrames":5}]}')
            Assert.equal(spec.steps[0].waitState, WaitState.Hidden)
            Assert.equal(spec.steps[0].timeoutFrames ?? 0, 5)
        })

        test("bounds parse as ints", () => {
            const spec = parseOrThrow(
                '{"name":"n","setup":{"kind":"ets-app","app":"a"},"steps":[' +
                '{"expect":"toHaveBounds","selector":{"kind":"testId","value":"x"},' +
                '"bounds":{"x":1,"y":2,"width":30,"height":40},"tolerance":2}]}')
            const bounds = spec.steps[0].bounds!
            Assert.equal(bounds.x, 1)
            Assert.equal(bounds.width, 30)
            Assert.equal(spec.steps[0].tolerance ?? 0, 2)
        })

        test("a2ui-case setup needs a caseFile", () => {
            parseShouldFail(
                '{"name":"n","setup":{"kind":"a2ui-case"},"steps":[{"action":"wait"}]}',
                "inline", "caseFile")
        })

        test("invalid JSON is a parse error", () => {
            parseShouldFail("{not json", "inline", "invalid JSON")
        })

        test("missing name and setup are rejected", () => {
            parseShouldFail('{"setup":{"kind":"ets-app","app":"a"},"steps":[{"action":"wait"}]}',
                "inline", "name")
            parseShouldFail('{"name":"n","steps":[{"action":"wait"}]}', "inline", "setup")
        })

        test("empty steps array is rejected", () => {
            parseShouldFail(
                '{"name":"n","setup":{"kind":"ets-app","app":"a"},"steps":[]}',
                "inline", "at least one step")
        })

        test("step needs exactly one of action/expect", () => {
            parseShouldFail(
                '{"name":"n","setup":{"kind":"ets-app","app":"a"},"steps":[{"name":"x"}]}',
                "inline", "action")
            parseShouldFail(
                '{"name":"n","setup":{"kind":"ets-app","app":"a"},' +
                '"steps":[{"action":"wait","expect":"toBeVisible"}]}',
                "inline", "both")
        })

        test("unknown action/expect kinds are rejected", () => {
            parseShouldFail(
                '{"name":"n","setup":{"kind":"ets-app","app":"a"},"steps":[{"action":"tap"}]}',
                "inline", "unknown action")
            parseShouldFail(
                '{"name":"n","setup":{"kind":"ets-app","app":"a"},' +
                '"steps":[{"expect":"toBePurple","selector":{"kind":"testId","value":"x"}}]}',
                "inline", "unknown expect")
        })

        test("per-kind field requirements are enforced", () => {
            const head = '{"name":"n","setup":{"kind":"ets-app","app":"a"},"steps":['
            parseShouldFail(`${head}{"action":"click"}]}`, "inline", "click needs")
            parseShouldFail(`${head}{"action":"type","selector":{"kind":"testId","value":"x"}}]}`,
                "inline", "value")
            parseShouldFail(`${head}{"action":"press"}]}`, "inline", "key")
            parseShouldFail(`${head}{"action":"scroll","x":1,"y":2,"deltaX":3}]}`,
                "inline", "deltaY")
            parseShouldFail(`${head}{"action":"swipe","x":1,"y":2,"toX":3}]}`,
                "inline", "toY")
            parseShouldFail(`${head}{"expect":"toHaveText","selector":{"kind":"testId","value":"x"}}]}`,
                "inline", "value")
            parseShouldFail(`${head}{"expect":"toHaveCount","selector":{"kind":"testId","value":"x"}}]}`,
                "inline", "count")
            parseShouldFail(`${head}{"expect":"toBeVisible"}]}`, "inline", "selector")
        })

        test("malformed selector is a parse error carrying the step index", () => {
            parseShouldFail(
                '{"name":"n","setup":{"kind":"ets-app","app":"a"},' +
                '"steps":[{"action":"click","selector":{"kind":"nope","value":"x"}}]}',
                "inline", "steps[0]")
        })

        test("toMatchGolden is whole-frame: no selector, golden name required, masks exclusive", () => {
            const spec = parseOrThrow(
                '{"name":"n","setup":{"kind":"ets-app","app":"a"},"steps":[' +
                '{"name":"frame","expect":"toMatchGolden","golden":"g",' +
                '"masks":[{"kind":"testId","value":"clock"}]}]}')
            Assert.equal(spec.steps[0].golden!, "g")
            Assert.isUndefined(spec.steps[0].selector, "whole-frame expect must not demand a selector")
            Assert.equal(spec.steps[0].masks!.length, 1)
            parseShouldFail(
                '{"name":"n","setup":{"kind":"ets-app","app":"a"},"steps":[{"expect":"toMatchGolden"}]}',
                "inline", "golden name")
            parseShouldFail(
                '{"name":"n","setup":{"kind":"ets-app","app":"a"},"steps":[' +
                '{"expect":"toBeVisible","selector":{"kind":"testId","value":"x"},"masks":[]}]}',
                "inline", "masks")
        })

        test("wire enums round trip and reject unknowns", () => {
            Assert.equal(specSetupKindToString(parseSpecSetupKind("ets-app")), "ets-app")
            Assert.equal(specActionKindToString(parseSpecActionKind("swipe")), "swipe")
            Assert.equal(specExpectKindToString(parseSpecExpectKind("toMatchGolden")), "toMatchGolden")
            let threw = false
            try {
                parseSpecActionKind("pinch")
            } catch (_) {
                threw = true
            }
            Assert.isTrue(threw, "unknown action wire string must throw")
            threw = false
            try {
                parseSpecExpectKind("toBeTall")
            } catch (_) {
                threw = true
            }
            Assert.isTrue(threw, "unknown expect wire string must throw")
        })
    })
}
