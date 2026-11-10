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
    indents,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"
import { Assert } from "@koalaui/harness"

const diagramSvg = "<svg xmlns='http://www.w3.org/2000/svg' width='80' height='40'><rect width='80' height='40' fill='#e74c3c'/></svg>"
const iconSvg = "<svg xmlns='http://www.w3.org/2000/svg' width='16' height='16'><circle cx='8' cy='8' r='8' fill='#3498db'/></svg>"

const markdownSource =
    "# Heading\n\n" +
    "A paragraph with **bold**, *italic*, and `code`, plus inline ![icon](" + iconSvg + ").\n\n" +
    "- bullet one\n" +
    "- bullet two\n\n" +
    "1. first\n" +
    "2. second\n\n" +
    "> quoted text\n\n" +
    "```\nconst x = 1\n```\n\n" +
    "```ts\n// a comment\nconst answer: number = 42\nfunction greet(name: string): string {\n  return `hi ${name}`\n}\n```\n\n" +
    "---\n\n" +
    "![diagram](" + diagramSvg + ")\n\n" +
    "![photo](asset://photo.png \"200x150\")\n"

@memo
function MarkdownTestApp(context: ApplicationContext) {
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

function requireDump(control: ApplicationControl): jsonx.JsonElement {
    const dump = control.getScreenSemantics()
    Assert.isTrue(dump !== undefined, "screen semantics dump should be available")
    return JSON.parseJsonElement(dump!)
}

export function testMarkdown(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "render",
            action: undefined,
            captureFrame: false,
            captureSemantics: false,
        },
        {
            name: "assert",
            action: (control: ApplicationControl) => {
                const root = requireDump(control)
                Assert.isTrue(textContains(root, "Heading"), "heading text should be present")
                Assert.isTrue(textContains(root, "bullet one"), "bullet list item should be present")
                Assert.isTrue(textContains(root, "first"), "numbered list item should be present")
                Assert.isTrue(textContains(root, "quoted text"), "blockquote text should be present")
                Assert.isTrue(textContains(root, "const x = 1"), "fenced code block should be present")
                Assert.isTrue(countNodesOfType(root, "image") >= 2, "standalone images should render as image nodes")
                Assert.isTrue(countNodesOfType(root, "separator") >= 1, "horizontal rule should render as a separator")
            },
            captureFrame: false,
            captureSemantics: false,
        },
    ]
    runHeadlessTest(MarkdownTestApp, steps, {
        testName: "markdown",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 400,
        frameHeight: 800,
    })
}
