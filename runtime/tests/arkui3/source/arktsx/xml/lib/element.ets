/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

class XmlContent {
    text: string = ""
    element: XmlElement | undefined = undefined
}

export class XmlElement {
    readonly name: string
    readonly attributes: Map<string, string> = new Map<string, string>()
    readonly children: Array<XmlElement> = []
    private readonly attributeOrder: Array<string> = []
    private readonly content: Array<XmlContent> = []

    constructor(name: string) {
        this.name = name
    }

    attribute(name: string): string | undefined {
        return this.attributes.get(name)
    }

    /** Sets an attribute, preserving first-set order; returns `this` for chaining. */
    setAttribute(name: string, value: string): XmlElement {
        if (!this.attributes.has(name)) {
            this.attributeOrder.push(name)
        }
        this.attributes.set(name, value)
        return this
    }

    /** Appends text content (empty runs are dropped); returns `this` for chaining. */
    appendText(text: string): XmlElement {
        if (text.length === 0) {
            return this
        }
        const item = new XmlContent()
        item.text = text
        this.content.push(item)
        return this
    }

    /** Appends a child element; returns `this` for chaining. */
    appendElement(child: XmlElement): XmlElement {
        const item = new XmlContent()
        item.element = child
        this.content.push(item)
        this.children.push(child)
        return this
    }

    textContent(): string {
        const parts: Array<string> = []
        this.collectText(parts)
        return parts.join("")
    }

    private collectText(parts: Array<string>): void {
        for (let i: int = 0; i < this.content.length; i++) {
            const item = this.content[i]
            const element = item.element
            if (element !== undefined) {
                element.collectText(parts)
            } else {
                parts.push(item.text)
            }
        }
    }

    firstChild(name?: string): XmlElement | undefined {
        for (let i: int = 0; i < this.children.length; i++) {
            const child = this.children[i]
            if (name === undefined) {
                return child
            }
            if (child.name === name) {
                return child
            }
        }
        return undefined
    }

    childrenNamed(name: string): Array<XmlElement> {
        const result: Array<XmlElement> = []
        for (let i: int = 0; i < this.children.length; i++) {
            const child = this.children[i]
            if (child.name === name) {
                result.push(child)
            }
        }
        return result
    }

    descendants(name: string): Array<XmlElement> {
        const result: Array<XmlElement> = []
        this.collectDescendants(name, result)
        return result
    }

    private collectDescendants(name: string, result: Array<XmlElement>): void {
        for (let i: int = 0; i < this.children.length; i++) {
            const child = this.children[i]
            if (child.name === name) {
                result.push(child)
            }
            child.collectDescendants(name, result)
        }
    }

    serialize(): string {
        const parts: Array<string> = []
        this.writeTo(parts)
        return parts.join("")
    }

    /**
     * Serializes with one element per line, indented by `indentStep` spaces per
     * nesting depth. Text-bearing elements stay on a single line; mixed content
     * (text and child elements together) inlines the children.
     */
    serializePretty(indentStep: int): string {
        const lines: Array<string> = []
        this.writePrettyLines(lines, 0, indentStep)
        return lines.join("\n")
    }

    private writePrettyLines(lines: Array<string>, depth: int, indentStep: int): void {
        const indent = indentation(depth, indentStep)
        const open = this.openTag()
        if (this.content.length === 0) {
            lines.push(`${indent}${open}/>`)
            return
        }
        if (this.hasTextContent()) {
            lines.push(`${indent}${open}>${this.inlineContent()}</${this.name}>`)
            return
        }
        lines.push(`${indent}${open}>`)
        for (let i: int = 0; i < this.content.length; i++) {
            const child = this.content[i].element
            if (child !== undefined) {
                child.writePrettyLines(lines, depth + 1, indentStep)
            }
        }
        lines.push(`${indent}</${this.name}>`)
    }

    private openTag(): string {
        const parts: Array<string> = ["<", this.name]
        for (let i: int = 0; i < this.attributeOrder.length; i++) {
            const name = this.attributeOrder[i]
            const value = this.attributes.get(name)
            if (value !== undefined) {
                parts.push(` ${name}="${escapeAttributeValue(value)}"`)
            }
        }
        return parts.join("")
    }

    private hasTextContent(): boolean {
        for (let i: int = 0; i < this.content.length; i++) {
            if (this.content[i].element === undefined) {
                return true
            }
        }
        return false
    }

    private inlineContent(): string {
        const parts: Array<string> = []
        for (let i: int = 0; i < this.content.length; i++) {
            const item = this.content[i]
            const element = item.element
            if (element !== undefined) {
                parts.push(element.serialize())
            } else {
                parts.push(escapeText(item.text))
            }
        }
        return parts.join("")
    }

    private writeTo(parts: Array<string>): void {
        parts.push(this.openTag())
        if (this.content.length === 0) {
            parts.push("/>")
            return
        }
        parts.push(">")
        for (let i: int = 0; i < this.content.length; i++) {
            const item = this.content[i]
            const element = item.element
            if (element !== undefined) {
                element.writeTo(parts)
            } else {
                parts.push(escapeText(item.text))
            }
        }
        parts.push("</")
        parts.push(this.name)
        parts.push(">")
    }
}

function indentation(depth: int, indentStep: int): string {
    let indent = ""
    for (let i: int = 0; i < depth * indentStep; i++) {
        indent += " "
    }
    return indent
}

function escapeText(text: string): string {
    let result = ""
    for (let i: int = 0; i < text.length; i++) {
        const code = text.charCodeAt(i)
        if (code === 38) {
            result += "&amp;"
        } else if (code === 60) {
            result += "&lt;"
        } else if (code === 62) {
            result += "&gt;"
        } else {
            result += text.substring(i, i + 1)
        }
    }
    return result
}

function escapeAttributeValue(text: string): string {
    let result = ""
    for (let i: int = 0; i < text.length; i++) {
        const code = text.charCodeAt(i)
        if (code === 38) {
            result += "&amp;"
        } else if (code === 60) {
            result += "&lt;"
        } else if (code === 62) {
            result += "&gt;"
        } else if (code === 34) {
            result += "&quot;"
        } else {
            result += text.substring(i, i + 1)
        }
    }
    return result
}
