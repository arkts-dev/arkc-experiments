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

import { Assert, suite, test } from "@koalaui/harness"
import {
    ChartType,
    deckFromData,
    Locale,
    LocalizedStrings,
    parseChartType,
    parseRichText,
    translate,
    trKey,
} from "../lib/index"

// A minimal LocalizedStrings for the i18n wiring test — the deck-facing path is
// `tr()`/`withLocalizedStrings` via ProvideDeckStrings; here the pure pieces are
// exercised directly (they are what the reactive path calls into).
class TestStrings extends LocalizedStrings {
    getLocale(): Locale {
        return Locale.of("en")
    }

    lookup(key: string): string | undefined {
        switch (key) {
            case "hello": return "Hello {0}"
            default: return undefined
        }
    }
}

export function main(): void {
    suite("preso rich text", () => {
        test("parses bold, italic, code and underline runs", () => {
            const segments = parseRichText("a **bold** and *italic*")
            Assert.equal(segments.length, 4)
            Assert.equal(segments[0].text, "a ")
            Assert.isFalse(segments[0].bold)
            Assert.equal(segments[1].text, "bold")
            Assert.isTrue(segments[1].bold)
            Assert.equal(segments[2].text, " and ")
            Assert.isFalse(segments[2].italic)
            Assert.equal(segments[3].text, "italic")
            Assert.isTrue(segments[3].italic)
        })

        test("parses code and underline spans", () => {
            const segments = parseRichText("`run` __under__")
            Assert.equal(segments.length, 3)
            Assert.isTrue(segments[0].code)
            Assert.equal(segments[0].text, "run")
            Assert.equal(segments[1].text, " ")
            Assert.isTrue(segments[2].underline)
            Assert.equal(segments[2].text, "under")
        })

        test("leaves unmatched markers and plain text intact", () => {
            const segments = parseRichText("no marker here")
            Assert.equal(segments.length, 1)
            Assert.equal(segments[0].text, "no marker here")
            Assert.isFalse(segments[0].bold)
        })
    })

    suite("preso chart", () => {
        test("parseChartType maps names and rejects unknowns", () => {
            Assert.equal(parseChartType("line"), ChartType.Line)
            Assert.equal(parseChartType("bar"), ChartType.Bar)
            try {
                parseChartType("scatter")
                Assert.fail("should have thrown for an unknown chart type")
            } catch (e) {
                Assert.isTrue(e.message.includes("unknown chart type"), e.message)
            }
        })
    })

    suite("preso data kinds", () => {
        test("deckFromData maps chart and table kinds", () => {
            const deck = deckFromData({
                title: "t",
                slides: [
                    { kind: "chart", title: "Trend", series: [{ name: "A", values: [1.0, 2.0, 3.0] }], chartType: "line" },
                    { kind: "chart", title: "Bars", series: [{ name: "B", values: [4.0, 5.0] }], chartType: "bar" },
                    { kind: "table", title: "Grid", headers: ["A", "B"], rows: [["1", "2"], ["3", "4"]] },
                ],
            })
            Assert.equal(deck.slideCount, 3)
            Assert.equal(deck.slideAt(0).title, "Trend")
            Assert.equal(deck.slideAt(0).fragmentCount, 0)
            Assert.equal(deck.slideAt(1).title, "Bars")
            Assert.equal(deck.slideAt(2).title, "Grid")
            Assert.equal(deck.slideAt(2).fragmentCount, 2)
        })

        test("deckFromData fails loudly on an unknown chart type", () => {
            try {
                deckFromData({ title: "t", slides: [{ kind: "chart", series: [], chartType: "scatter" }] })
                Assert.fail("should have thrown for an unknown chart type")
            } catch (e) {
                Assert.isTrue(e.message.includes("unknown chart type"), e.message)
            }
        })
    })

    suite("preso i18n", () => {
        test("translate resolves a key with positional args and falls back to the key", () => {
            const strings = new TestStrings()
            Assert.equal(translate(strings, "hello", ["World"]), "Hello World")
            Assert.equal(translate(strings, "missing"), "missing")
        })

        test("LocalizedStringKey resolves against a strings instance", () => {
            const key = trKey("hello", ["Alice"])
            Assert.equal(key.resolve(new TestStrings()), "Hello Alice")
        })
    })
}
