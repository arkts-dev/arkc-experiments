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

import { Assert, test } from "@koalaui/harness"
import { parseXml, xmlToString, XmlSyntaxError } from "arktsx.xml"

const yandexResultsXml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n" +
    "<yandexsearch>\n <response>\n  <results>\n   <grouping>\n" +
    "    <group>\n     <doc>\n      <url>https://example.com/a</url>\n" +
    "      <title>Result <hlword>one</hlword> title</title>\n" +
    "      <headline>Headline A</headline>\n" +
    "      <passages><passage>First <hlword>passage</hlword></passage>" +
    "<passage>Second passage</passage></passages>\n" +
    "      <domain>example.com</domain>\n     </doc>\n    </group>\n" +
    "    <group>\n     <doc>\n      <url>https://example.org/b</url>\n" +
    "      <title>Plain title</title>\n" +
    "      <passages><passage>Only passage</passage></passages>\n" +
    "      <domain>example.org</domain>\n     </doc>\n    </group>\n" +
    "   </grouping>\n  </results>\n </response>\n</yandexsearch>"

function expectXmlError(text: string, match: string): void {
    let caught: Error | undefined = undefined
    try {
        parseXml(text)
    } catch (e) {
        caught = e as Error
    }
    Assert.isTrue(caught !== undefined, `expected XmlSyntaxError containing '${match}'`)
    Assert.isTrue(caught!.message.includes(match), `message '${caught!.message}' should contain '${match}'`)
    Assert.isTrue(caught instanceof XmlSyntaxError, "should be XmlSyntaxError")
}

export function main(): void {
    test("nested elements and traversal", () => {
        const root = parseXml("<a><b><c>deep</c></b><b2/></a>")
        Assert.strictEqual(root.name, "a")
        Assert.strictEqual(root.children.length, 2)
        Assert.strictEqual(root.firstChild("b")!.firstChild("c")!.textContent(), "deep")
        Assert.isTrue(root.firstChild("missing") === undefined)
        Assert.strictEqual(root.childrenNamed("b").length, 1)
    })

    test("self-closing tags", () => {
        const root = parseXml("<a><br/><br/><hr /></a>")
        Assert.strictEqual(root.childrenNamed("br").length, 2)
        Assert.strictEqual(root.childrenNamed("hr").length, 1)
    })

    test("namespace-prefixed names are kept raw", () => {
        const root = parseXml("<y:doc xmlns:y=\"urn:x\"><y:url>u</y:url></y:doc>")
        Assert.strictEqual(root.name, "y:doc")
        Assert.strictEqual(root.attribute("xmlns:y"), "urn:x")
        Assert.strictEqual(root.firstChild("y:url")!.textContent(), "u")
    })

    test("attributes in single and double quotes with entities", () => {
        const root = parseXml("<a x='1' y=\"a &amp; b\"/>")
        Assert.strictEqual(root.attribute("x"), "1")
        Assert.strictEqual(root.attribute("y"), "a & b")
        Assert.isTrue(root.attribute("missing") === undefined)
    })

    test("descendants in document order", () => {
        const root = parseXml(yandexResultsXml)
        const docs = root.descendants("doc")
        Assert.strictEqual(docs.length, 2)
        Assert.strictEqual(docs[0].firstChild("url")!.textContent(), "https://example.com/a")
        Assert.strictEqual(docs[1].firstChild("url")!.textContent(), "https://example.org/b")
    })

    test("predefined entities", () => {
        const root = parseXml("<a>&amp;&lt;&gt;&quot;&apos;</a>")
        Assert.strictEqual(root.textContent(), "&<>\"'")
    })

    test("numeric character references", () => {
        Assert.strictEqual(parseXml("<a>&#65;</a>").textContent(), "A")
        Assert.strictEqual(parseXml("<a>&#x41;</a>").textContent(), "A")
        Assert.strictEqual(parseXml("<a>&#x430;</a>").textContent(), "а")
    })

    test("astral code point becomes a surrogate pair", () => {
        const text = parseXml("<a>&#x1F600;</a>").textContent()
        Assert.strictEqual(text.length, 2)
        Assert.strictEqual(text.charCodeAt(0), 0xD83D)
        Assert.strictEqual(text.charCodeAt(1), 0xDE00)
    })

    test("CDATA content is kept verbatim", () => {
        const root = parseXml("<a><![CDATA[ <raw> & text ]]></a>")
        Assert.strictEqual(root.textContent(), " <raw> & text ")
    })

    test("inline highlight elements are flattened into ordered text", () => {
        const root = parseXml(yandexResultsXml)
        const docs = root.descendants("doc")
        Assert.strictEqual(docs[0].firstChild("title")!.textContent(), "Result one title")
    })

    test("passages are addressable per document", () => {
        const root = parseXml(yandexResultsXml)
        const docs = root.descendants("doc")
        const passages = docs[0].firstChild("passages")!.childrenNamed("passage")
        Assert.strictEqual(passages.length, 2)
        Assert.strictEqual(passages[0].textContent(), "First passage")
        Assert.strictEqual(passages[1].textContent(), "Second passage")
    })

    test("error element exposes its code attribute", () => {
        const root = parseXml("<yandexsearch><response><error code=\"15\"/></response></yandexsearch>")
        const error = root.descendants("error")[0]
        Assert.strictEqual(error.attribute("code"), "15")
    })

    test("declaration, comments, processing instructions and DOCTYPE are skipped", () => {
        const prolog = "<?xml version=\"1.0\" encoding=\"utf-8\"?>" +
            "<!-- generated -->" +
            "<?instruction do nothing?>" +
            "<!DOCTYPE yandexsearch [ <!ENTITY x \"y\"> ]>"
        const root = parseXml(`${prolog}<a>text</a><!-- trailing -->`)
        Assert.strictEqual(root.name, "a")
        Assert.strictEqual(root.textContent(), "text")
    })

    test("whitespace-only runs between elements are dropped", () => {
        const root = parseXml("<a>\n  <b>x</b>\n  <b>y</b>\n</a>")
        Assert.strictEqual(root.textContent(), "xy")
    })

    test("whitespace-only run inside an element is dropped", () => {
        Assert.strictEqual(parseXml("<title> </title>").textContent(), "")
    })

    test("pretty-printed document matches its compact equivalent", () => {
        const pretty = parseXml(yandexResultsXml)
        const compact = parseXml("<yandexsearch><response><results><grouping>" +
            "<group><doc><url>https://example.com/a</url><title>Result <hlword>one</hlword> title</title>" +
            "<headline>Headline A</headline><passages><passage>First <hlword>passage</hlword></passage>" +
            "<passage>Second passage</passage></passages><domain>example.com</domain></doc></group>" +
            "<group><doc><url>https://example.org/b</url><title>Plain title</title>" +
            "<passages><passage>Only passage</passage></passages><domain>example.org</domain></doc></group>" +
            "</grouping></results></response></yandexsearch>")
        Assert.strictEqual(pretty.textContent(), compact.textContent())
        Assert.strictEqual(pretty.descendants("doc").length, 2)
    })

    test("mismatched closing tag", () => {
        expectXmlError("<a><b></a>", "mismatched closing tag")
    })

    test("unclosed element", () => {
        expectXmlError("<a>", "is not closed")
    })

    test("content after root element", () => {
        expectXmlError("<a></a><b/>", "after the root element")
    })

    test("unknown entity", () => {
        expectXmlError("<a>&nbsp;</a>", "unknown entity")
    })

    test("malformed character reference", () => {
        expectXmlError("<a>&#xZZ;</a>", "character reference")
    })

    test("duplicate attribute", () => {
        expectXmlError("<a x=\"1\" x=\"2\"/>", "duplicate attribute")
    })

    test("unterminated attribute value", () => {
        expectXmlError("<a x=\"1></a>", "not allowed in an attribute value")
    })

    test("text without a root element", () => {
        expectXmlError("plain text", "before the root element")
    })

    test("empty input", () => {
        expectXmlError("", "no root element")
    })

    test("excessive nesting is rejected", () => {
        let depthBomb = ""
        for (let i: int = 0; i < 600; i++) {
            depthBomb += "<a>"
        }
        expectXmlError(depthBomb, "nesting is too deep")
    })

    test("error carries line number", () => {
        let caught: Error | undefined = undefined
        try {
            parseXml("<?xml version=\"1.0\"?>\n<!-- comment -->\n<a><b></a>")
        } catch (e) {
            caught = e as Error
        }
        Assert.isTrue(caught !== undefined, "expected a syntax error")
        const syntax = caught as XmlSyntaxError
        Assert.strictEqual(syntax.line, 3)
    })

    test("attributes, text and entities survive a round trip", () => {
        const once = parseXml("<msg lang=\"en\">a &amp; b</msg>")
        const serialized = xmlToString(once)
        const twice = parseXml(serialized)
        Assert.strictEqual(twice.attribute("lang"), "en")
        Assert.strictEqual(twice.textContent(), "a & b")
    })

    test("yandex document survives a structural round trip", () => {
        const once = parseXml(yandexResultsXml)
        const twice = parseXml(xmlToString(once))
        Assert.strictEqual(twice.descendants("doc").length, 2)
        Assert.strictEqual(twice.descendants("doc")[0].firstChild("title")!.textContent(), "Result one title")
    })

    test("contentless elements serialize self-closed", () => {
        const once = parseXml("<a><b/><c>x</c></a>")
        const twice = parseXml(xmlToString(once))
        Assert.strictEqual(twice.childrenNamed("b").length, 1)
        Assert.strictEqual(twice.childrenNamed("b")[0].children.length, 0)
        Assert.strictEqual(twice.childrenNamed("c")[0].textContent(), "x")
    })
}
