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

import { Assert, test } from "@koalaui/harness"
import { parseXml, XmlElement, xmlToString } from "arktsx.xml"

export function main(): void {
    test("chained construction builds a nested document", () => {
        const document = new XmlElement("p:sld")
            .setAttribute("xmlns:a", "urn:a")
            .appendElement(
                new XmlElement("p:cSld")
                    .appendElement(new XmlElement("p:spTree")))
        Assert.strictEqual(
            xmlToString(document),
            '<p:sld xmlns:a="urn:a"><p:cSld><p:spTree/></p:cSld></p:sld>')
    })

    test("text and attribute values escape per context", () => {
        const node = new XmlElement("item")
            .setAttribute("name", `A & B <C> "D"`)
            .appendText(`1 & 2 < 3`)
        Assert.strictEqual(
            xmlToString(node),
            '<item name="A &amp; B &lt;C&gt; &quot;D&quot;">1 &amp; 2 &lt; 3</item>')
    })

    test("attribute insertion order is preserved", () => {
        const node = new XmlElement("e")
            .setAttribute("z", "1")
            .setAttribute("a", "2")
        Assert.strictEqual(xmlToString(node), '<e z="1" a="2"/>')
    })

    test("pretty printing indents per depth and keeps text on one line", () => {
        const document = new XmlElement("root")
            .setAttribute("id", "r")
            .appendElement(new XmlElement("empty"))
            .appendElement(new XmlElement("leaf").appendText("hi"))
            .appendElement(
                new XmlElement("branch")
                    .appendElement(new XmlElement("twig")))
        Assert.strictEqual(
            xmlToString(document, 2),
            '<root id="r">\n' +
            '  <empty/>\n' +
            '  <leaf>hi</leaf>\n' +
            '  <branch>\n' +
            '    <twig/>\n' +
            '  </branch>\n' +
            '</root>')
    })

    test("pretty output round-trips through the parser", () => {
        const document = new XmlElement("msg")
            .setAttribute("lang", "en")
            .appendElement(new XmlElement("body").appendText("a & b"))
        const parsed = parseXml(xmlToString(document, 2))
        Assert.strictEqual(parsed.attribute("lang"), "en")
        Assert.strictEqual(parsed.firstChild("body")!.textContent(), "a & b")
    })
}
