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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    ApplicationContext,
    ApplicationControl,
    Column,
    Markdown,
    tokenizeTypeScript,
    CodeToken,
    CodeTokenKind,
    indents,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"
import { Assert } from "@koalaui/harness"

const tsSource =
    "// a comment\n" +
    "const answer: number = 42\n" +
    "function greet(name: string): string {\n" +
    "  return `hi ${name}`\n" +
    "}\n"

const markdownSource =
    "```\nconst x = 1\n```\n\n" +
    "```ts\n" + tsSource + "```\n"

@memo
function MarkdownCodeHighlightTestApp(context: ApplicationContext) {
    Column({
        widthSpec: "100%",
        heightSpec: "100%",
        padding: indents(16, 16),
    }) {
        Markdown(markdownSource)
    }
}

function textContains(root: jsonx.JsonElement, needle: string): boolean {
    const text = root.tryGetElement("text")
    if (text !== undefined && text.jsonType === jsonx.JsonType.JsonString && text.asString().indexOf(needle) >= 0) {
        return true
    }
    const children = root.tryGetElement("children")
    if (children !== undefined && children.jsonType === jsonx.JsonType.JsonArray) {
        const arr = children.asArray()
        for (let i = 0; i < arr.length; i++) {
            if (textContains(arr[i], needle)) {
                return true
            }
        }
    }
    return false
}

function countNodesOfType(root: jsonx.JsonElement, type: string): int {
    let count = 0
    const typeElem = root.tryGetElement("type")
    if (typeElem !== undefined && typeElem.jsonType === jsonx.JsonType.JsonString && typeElem.asString() === type) {
        count++
    }
    const children = root.tryGetElement("children")
    if (children !== undefined && children.jsonType === jsonx.JsonType.JsonArray) {
        const arr = children.asArray()
        for (let i = 0; i < arr.length; i++) {
            count += countNodesOfType(arr[i], type)
        }
    }
    return count
}

function countExactText(root: jsonx.JsonElement, exact: string): int {
    let count = 0
    const text = root.tryGetElement("text")
    if (text !== undefined && text.jsonType === jsonx.JsonType.JsonString && text.asString() === exact) {
        count++
    }
    const children = root.tryGetElement("children")
    if (children !== undefined && children.jsonType === jsonx.JsonType.JsonArray) {
        const arr = children.asArray()
        for (let i = 0; i < arr.length; i++) {
            count += countExactText(arr[i], exact)
        }
    }
    return count
}

function requireDump(control: ApplicationControl): jsonx.JsonElement {
    const dump = control.getScreenSemantics()
    Assert.isTrue(dump !== undefined, "screen semantics dump should be available")
    return JSON.parseJsonElement(dump!)
}

function hasToken(tokens: CodeToken[], kind: CodeTokenKind, text: string): boolean {
    for (let i = 0; i < tokens.length; i++) {
        if (tokens[i].kind === kind && tokens[i].text === text) {
            return true
        }
    }
    return false
}

function countToken(tokens: CodeToken[], kind: CodeTokenKind, text: string): int {
    let count = 0
    for (let i = 0; i < tokens.length; i++) {
        if (tokens[i].kind === kind && tokens[i].text === text) {
            count++
        }
    }
    return count
}

function assertTypeScriptTokens(): void {
    const tokens = tokenizeTypeScript(tsSource)
    Assert.isTrue(tokens.length > 0, "tokenizer should produce tokens for TypeScript source")
    Assert.isTrue(hasToken(tokens, CodeTokenKind.Keyword, "const"), "const keyword should tokenize")
    Assert.isTrue(hasToken(tokens, CodeTokenKind.Keyword, "function"), "function keyword should tokenize")
    Assert.isTrue(hasToken(tokens, CodeTokenKind.Keyword, "return"), "return keyword should tokenize")
    Assert.isTrue(hasToken(tokens, CodeTokenKind.Keyword, "number"), "number type keyword should tokenize")
    Assert.isTrue(countToken(tokens, CodeTokenKind.Keyword, "string") === 2, "string type keyword should tokenize twice")
    Assert.isTrue(hasToken(tokens, CodeTokenKind.StringLiteral, "`hi ${name}`"), "template literal should tokenize as a string")
    Assert.isTrue(hasToken(tokens, CodeTokenKind.Comment, "// a comment"), "line comment should tokenize as a comment")
    Assert.isTrue(hasToken(tokens, CodeTokenKind.NumberLiteral, "42"), "integer literal should tokenize as a number")
    Assert.isTrue(hasToken(tokens, CodeTokenKind.Plain, "answer"), "identifier should tokenize as plain text")

    const edgeTokens = tokenizeTypeScript("'single' \"double\" /* block */ 3.14 _under $dollar")
    Assert.isTrue(hasToken(edgeTokens, CodeTokenKind.StringLiteral, "'single'"), "single-quoted string should tokenize")
    Assert.isTrue(hasToken(edgeTokens, CodeTokenKind.StringLiteral, "\"double\""), "double-quoted string should tokenize")
    Assert.isTrue(hasToken(edgeTokens, CodeTokenKind.Comment, "/* block */"), "block comment should tokenize")
    Assert.isTrue(hasToken(edgeTokens, CodeTokenKind.NumberLiteral, "3.14"), "float literal should tokenize as a number")
    Assert.isTrue(hasToken(edgeTokens, CodeTokenKind.Plain, "_under"), "underscore identifier should tokenize as plain text")
}

export function testMarkdownCodeHighlight(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "render",
            action: undefined,
            captureFrame: true,
            captureSemantics: false,
        },
        {
            name: "assert",
            action: (control: ApplicationControl) => {
                const root = requireDump(control)
                Assert.isTrue(textContains(root, "const x = 1"), "plain fenced code block should render")
                Assert.isTrue(countExactText(root, "const x = 1") === 1, "plain code block should be a single text node")
                Assert.isTrue(countNodesOfType(root, "text") >= 2, "both code blocks should produce text nodes")
                assertTypeScriptTokens()
            },
            captureFrame: false,
            captureSemantics: false,
        },
    ]
    runHeadlessTest(MarkdownCodeHighlightTestApp, steps, {
        testName: "markdown-code-highlight",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 400,
        frameHeight: 800,
    })
}
