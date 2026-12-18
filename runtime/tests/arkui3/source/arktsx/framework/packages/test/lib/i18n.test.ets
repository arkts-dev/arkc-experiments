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

import { Assert, Async } from "@koalaui/harness"
import {
    Locale,
    TextDirection,
    resolveLocale,
    textDirectionForLocale,
    detectTextDirection,
    LocalizedStrings,
    LocalizedStringKey,
    trKey,
    pluralCategory,
    PluralCategory,
    plural,
    formatNumber,
    formatDate,
    formatCurrency,
    formatMessage,
    MessageArgs,
} from "arktsx.ui/i18n"

// ---------------------------------------------------------------------------
// Test Locale implementations
// ---------------------------------------------------------------------------

class TestStringsEn extends LocalizedStrings {
    getLocale(): Locale { return Locale.EN_US }
    lookup(key: string): string | undefined {
        switch (key) {
            case "hello": return "Hello World"
            case "greeting": return "Hello, {0}"
            case "itemCount": return "You have {0} items"
            default: return undefined
        }
    }
}

class TestStringsZh extends LocalizedStrings {
    getLocale(): Locale { return Locale.ZH_CN }
    lookup(key: string): string | undefined {
        switch (key) {
            case "hello": return "你好世界"
            case "greeting": return "你好, {0}"
            case "itemCount": return "你有 {0} 个项目"
            default: return undefined
        }
    }
}

class TestStringsAr extends LocalizedStrings {
    getLocale(): Locale { return new Locale("ar") }
    lookup(key: string): string | undefined {
        switch (key) {
            case "hello": return "مرحبا بالعالم"
            default: return undefined
        }
    }
}

// ---------------------------------------------------------------------------
// Phase 1 Tests: Locale class
// ---------------------------------------------------------------------------

async function testLocaleClass(): Promise<void> {
    await Async.suite("Locale", async () => {
        await Async.test("BCP 47 parsing: language only", async () => {
            const loc = new Locale("en")
            Assert.equal(loc.language, "en")
            Assert.equal(loc.script, undefined)
            Assert.equal(loc.region, undefined)
            Assert.equal(loc.tag, "en")
        })

        await Async.test("BCP 47 parsing: language-region", async () => {
            const loc = new Locale("en-US")
            Assert.equal(loc.language, "en")
            Assert.equal(loc.script, undefined)
            Assert.equal(loc.region, "US")
            Assert.equal(loc.tag, "en-US")
        })

        await Async.test("BCP 47 parsing: language-script-region", async () => {
            const loc = new Locale("zh-Hans-CN")
            Assert.equal(loc.language, "zh")
            Assert.equal(loc.script, "Hans")
            Assert.equal(loc.region, "CN")
            Assert.equal(loc.tag, "zh-Hans-CN")
        })

        await Async.test("Locale.of factory", async () => {
            const loc = Locale.of("fr")
            Assert.equal(loc.language, "fr")
            Assert.equal(loc.tag, "fr")
        })

        await Async.test("Locale.ofLanguageRegion factory", async () => {
            const loc = Locale.ofLanguageRegion("pt", "BR")
            Assert.equal(loc.language, "pt")
            Assert.equal(loc.region, "BR")
            Assert.equal(loc.tag, "pt-BR")
        })

        await Async.test("Locale.equals", async () => {
            const a = new Locale("en-US")
            const b = new Locale("en-US")
            const c = new Locale("en-GB")
            Assert.equal(a.equals(b), true)
            Assert.equal(a.equals(c), false)
        })

        await Async.test("Locale.matchesLanguage", async () => {
            const us = new Locale("en-US")
            const gb = new Locale("en-GB")
            const fr = new Locale("fr-FR")
            Assert.equal(us.matchesLanguage(gb), true)
            Assert.equal(us.matchesLanguage(fr), false)
        })

        await Async.test("Static constants", async () => {
            Assert.equal(Locale.EN_US.tag, "en-US")
            Assert.equal(Locale.ZH_CN.language, "zh")
            Assert.equal(Locale.DEFAULT.tag, "en-US")
        })
    })
}

// ---------------------------------------------------------------------------
// Phase 1 Tests: Text direction detection
// ---------------------------------------------------------------------------

async function testTextDirection(): Promise<void> {
    await Async.suite("TextDirection", async () => {
        await Async.test("textDirectionForLocale: LTR languages", async () => {
            Assert.equal(textDirectionForLocale(new Locale("en-US")), TextDirection.LTR)
            Assert.equal(textDirectionForLocale(new Locale("zh-CN")), TextDirection.LTR)
            Assert.equal(textDirectionForLocale(new Locale("fr")), TextDirection.LTR)
            Assert.equal(textDirectionForLocale(new Locale("ja")), TextDirection.LTR)
            Assert.equal(textDirectionForLocale(new Locale("ko")), TextDirection.LTR)
        })

        await Async.test("textDirectionForLocale: RTL languages", async () => {
            Assert.equal(textDirectionForLocale(new Locale("ar")), TextDirection.RTL)
            Assert.equal(textDirectionForLocale(new Locale("he")), TextDirection.RTL)
            Assert.equal(textDirectionForLocale(new Locale("fa")), TextDirection.RTL)
            Assert.equal(textDirectionForLocale(new Locale("ur")), TextDirection.RTL)
        })

        await Async.test("detectTextDirection: Latin text", async () => {
            Assert.equal(detectTextDirection("Hello World"), TextDirection.LTR)
            Assert.equal(detectTextDirection(""), TextDirection.LTR)
            Assert.equal(detectTextDirection("123"), TextDirection.LTR)
        })

        await Async.test("detectTextDirection: Chinese text", async () => {
            Assert.equal(detectTextDirection("你好世界"), TextDirection.LTR)
        })

        await Async.test("detectTextDirection: Arabic text", async () => {
            Assert.equal(detectTextDirection("مرحبا"), TextDirection.RTL)
            Assert.equal(detectTextDirection("العالم"), TextDirection.RTL)
        })

        await Async.test("detectTextDirection: Hebrew text", async () => {
            Assert.equal(detectTextDirection("שלום"), TextDirection.RTL)
        })

        await Async.test("detectTextDirection: Mixed text returns RTL if any RTL", async () => {
            Assert.equal(detectTextDirection("Hello مرحبا"), TextDirection.RTL)
        })
    })
}

// ---------------------------------------------------------------------------
// Phase 1 Tests: Locale resolution
// ---------------------------------------------------------------------------

async function testLocaleResolution(): Promise<void> {
    await Async.suite("resolveLocale", async () => {
        await Async.test("Exact tag match", async () => {
            const preferred = [new Locale("fr-FR"), new Locale("en-US")]
            const supported = [new Locale("de-DE"), new Locale("en-US"), new Locale("ja-JP")]
            const result = resolveLocale(preferred, supported)
            Assert.equal(result.tag, "en-US")
        })

        await Async.test("Language match when no exact match", async () => {
            const preferred = [new Locale("fr-FR")]
            const supported = [new Locale("de-DE"), new Locale("fr-CA")]
            const result = resolveLocale(preferred, supported)
            Assert.equal(result.tag, "fr-CA")
        })

        await Async.test("First preferred wins over exact match of second", async () => {
            const preferred = [new Locale("ja-JP"), new Locale("en-US")]
            const supported = [new Locale("en-US"), new Locale("ja-JP")]
            const result = resolveLocale(preferred, supported)
            Assert.equal(result.tag, "ja-JP")
        })

        await Async.test("Fallback to first supported when no match", async () => {
            const preferred = [new Locale("ko-KR")]
            const supported = [new Locale("en-US"), new Locale("ja-JP")]
            const result = resolveLocale(preferred, supported)
            Assert.equal(result.tag, "en-US")
        })

        await Async.test("Empty supported returns default", async () => {
            const preferred = [new Locale("en-US")]
            const supported: Locale[] = []
            const result = resolveLocale(preferred, supported, new Locale("de-DE"))
            Assert.equal(result.tag, "de-DE")
        })

        await Async.test("Default fallback when not specified", async () => {
            const preferred = [new Locale("ko-KR")]
            const supported: Locale[] = []
            const result = resolveLocale(preferred, supported)
            Assert.equal(result.tag, "en-US")
        })
    })
}

// ---------------------------------------------------------------------------
// Phase 2 Tests: LocalizedStringKey
// ---------------------------------------------------------------------------

async function testLocalizedStringKey(): Promise<void> {
    await Async.suite("LocalizedStringKey", async () => {
        await Async.test("resolve simple key", async () => {
            const key = new LocalizedStringKey("hello")
            const result = key.resolve(new TestStringsEn())
            Assert.equal(result, "Hello World")
        })

        await Async.test("resolve with positional args", async () => {
            const key = new LocalizedStringKey("greeting", ["Alice"])
            const result = key.resolve(new TestStringsEn())
            Assert.equal(result, "Hello, Alice")
        })

        await Async.test("resolve with multiple positional args", async () => {
            const key = new LocalizedStringKey("itemCount", ["5"])
            const result = key.resolve(new TestStringsEn())
            Assert.equal(result, "You have 5 items")
        })

        await Async.test("resolve falls back to key when not found", async () => {
            const key = new LocalizedStringKey("nonexistent")
            const result = key.resolve(new TestStringsEn())
            Assert.equal(result, "nonexistent")
        })

        await Async.test("resolve Chinese translation", async () => {
            const key = new LocalizedStringKey("hello")
            const result = key.resolve(new TestStringsZh())
            Assert.equal(result, "你好世界")
        })

        await Async.test("resolve Chinese with args", async () => {
            const key = new LocalizedStringKey("greeting", ["小明"])
            const result = key.resolve(new TestStringsZh())
            Assert.equal(result, "你好, 小明")
        })

        await Async.test("resolve Arabic translation", async () => {
            const key = new LocalizedStringKey("hello")
            const result = key.resolve(new TestStringsAr())
            Assert.equal(result, "مرحبا بالعالم")
        })

        await Async.test("trKey creates LocalizedStringKey", async () => {
            const key = trKey("hello")
            Assert.equal(key.key, "hello")
            Assert.equal(key.args.length, 0)
        })

        await Async.test("trKey with args", async () => {
            const key = trKey("greeting", ["Bob"])
            Assert.equal(key.key, "greeting")
            Assert.equal(key.args.length, 1)
            Assert.equal(key.args[0], "Bob")
        })
    })
}

// ---------------------------------------------------------------------------
// Phase 2 Tests: LocalizedStrings base class
// ---------------------------------------------------------------------------

async function testLocalizedStringsBase(): Promise<void> {
    await Async.suite("LocalizedStrings", async () => {
        await Async.test("getLocale returns correct locale", async () => {
            const en = new TestStringsEn()
            Assert.equal(en.getLocale().language, "en")

            const zh = new TestStringsZh()
            Assert.equal(zh.getLocale().language, "zh")
        })

        await Async.test("lookup returns undefined for missing keys", async () => {
            const en = new TestStringsEn()
            Assert.equal(en.lookup("missing_key"), undefined)
        })

        await Async.test("lookup returns string for existing keys", async () => {
            const en = new TestStringsEn()
            Assert.equal(en.lookup("hello"), "Hello World")
        })
    })
}

// ---------------------------------------------------------------------------
// Phase 3 Tests: Plural rules
// ---------------------------------------------------------------------------

async function testPluralCategory(): Promise<void> {
    await Async.suite("pluralCategory", async () => {
        await Async.test("English: one for 1, other for rest", async () => {
            Assert.equal(pluralCategory(1, "en"), PluralCategory.ONE)
            Assert.equal(pluralCategory(0, "en"), PluralCategory.OTHER)
            Assert.equal(pluralCategory(2, "en"), PluralCategory.OTHER)
            Assert.equal(pluralCategory(100, "en"), PluralCategory.OTHER)
        })

        await Async.test("Chinese: always other", async () => {
            Assert.equal(pluralCategory(1, "zh"), PluralCategory.OTHER)
            Assert.equal(pluralCategory(5, "zh"), PluralCategory.OTHER)
            Assert.equal(pluralCategory(100, "zh"), PluralCategory.OTHER)
        })

        await Async.test("Russian: one/few/many/other", async () => {
            Assert.equal(pluralCategory(1, "ru"), PluralCategory.ONE)    // 1
            Assert.equal(pluralCategory(2, "ru"), PluralCategory.FEW)    // 2
            Assert.equal(pluralCategory(5, "ru"), PluralCategory.MANY)   // 5
            Assert.equal(pluralCategory(21, "ru"), PluralCategory.ONE)   // 21
            Assert.equal(pluralCategory(22, "ru"), PluralCategory.FEW)   // 22
        })

        await Async.test("Arabic: zero/one/two/few/many/other", async () => {
            Assert.equal(pluralCategory(0, "ar"), PluralCategory.ZERO)
            Assert.equal(pluralCategory(1, "ar"), PluralCategory.ONE)
            Assert.equal(pluralCategory(2, "ar"), PluralCategory.TWO)
            Assert.equal(pluralCategory(3, "ar"), PluralCategory.FEW)
            Assert.equal(pluralCategory(11, "ar"), PluralCategory.MANY)
            Assert.equal(pluralCategory(100, "ar"), PluralCategory.OTHER)
        })

        await Async.test("Polish: one/few/many/other", async () => {
            Assert.equal(pluralCategory(1, "pl"), PluralCategory.ONE)
            Assert.equal(pluralCategory(2, "pl"), PluralCategory.FEW)
            Assert.equal(pluralCategory(5, "pl"), PluralCategory.MANY)
            Assert.equal(pluralCategory(22, "pl"), PluralCategory.FEW)
        })
    })
}

async function testPlural(): Promise<void> {
    await Async.suite("plural", async () => {
        await Async.test("English: one vs other", async () => {
            const r1: string = plural(1, Locale.EN_US,
                undefined, "{value} item", undefined, undefined, undefined, "{value} items")
            Assert.equal(r1, "1 item")

            const r5: string = plural(5, Locale.EN_US,
                undefined, "{value} item", undefined, undefined, undefined, "{value} items")
            Assert.equal(r5, "5 items")
        })

        await Async.test("Russian: one/few/many fallback", async () => {
            const r1: string = plural(1, new Locale("ru"),
                undefined, "один", undefined, "мало", "много", "другое")
            Assert.equal(r1, "один")

            const r3: string = plural(3, new Locale("ru"),
                undefined, "один", undefined, "мало", "много", "другое")
            Assert.equal(r3, "мало")

            const r5: string = plural(5, new Locale("ru"),
                undefined, "один", undefined, "мало", "много", "другое")
            Assert.equal(r5, "много")
        })

        await Async.test("Arabic: zero form", async () => {
            const r0: string = plural(0, new Locale("ar"),
                "لا شيء", "واحد", "اثنان", "قليل", "كثير", "أخرى")
            Assert.equal(r0, "لا شيء")
        })
    })
}

// ---------------------------------------------------------------------------
// Phase 3 Tests: Number formatting
// ---------------------------------------------------------------------------

async function testFormatNumber(): Promise<void> {
    await Async.suite("formatNumber", async () => {
        await Async.test("English locale: comma grouping, dot decimal", async () => {
            const r: string = formatNumber(1234567.89, Locale.EN_US)
            Assert.equal(r, "1,234,567.89")
        })

        await Async.test("English: zero", async () => {
            Assert.equal(formatNumber(0, Locale.EN_US), "0")
        })

        await Async.test("German locale: space grouping, comma decimal", async () => {
            const r: string = formatNumber(1234567.89, new Locale("de"))
            Assert.equal(r, "1 234 567,89")
        })

        await Async.test("Minimum fraction digits", async () => {
            const r: string = formatNumber(1234, Locale.EN_US,
                { minimumFractionDigits: 2 })
            Assert.equal(r, "1,234.00")
        })
    })
}

async function testFormatCurrency(): Promise<void> {
    await Async.suite("formatCurrency", async () => {
        await Async.test("USD in en-US", async () => {
            const r: string = formatCurrency(29.99, "USD", Locale.EN_US)
            Assert.equal(r, "$29.99")
        })

        await Async.test("EUR in German", async () => {
            const r: string = formatCurrency(29.99, "EUR", new Locale("de"))
            Assert.equal(r, "29,99 €")
        })
    })
}

async function testFormatDate(): Promise<void> {
    await Async.suite("formatDate", async () => {
        // Use a fixed date: 2026-07-28 (matches today)
        const d: Date = new Date(2026, 6, 28)  // July 28, 2026

        await Async.test("ISO format", async () => {
            const r: string = formatDate(d, Locale.EN_US, "iso")
            Assert.equal(r, "2026-07-28")
        })

        await Async.test("Medium format (default)", async () => {
            const r: string = formatDate(d, Locale.EN_US, "medium")
            Assert.equal(r, "Jul 28, 2026")
        })

        await Async.test("Short format", async () => {
            const r: string = formatDate(d, Locale.EN_US, "short")
            Assert.equal(r, "07/28/26")
        })

        await Async.test("Chinese locale", async () => {
            const r: string = formatDate(d, new Locale("zh"), "medium")
            // medium uses abbreviated month names
            Assert.equal(r, "7月 28, 2026")
        })
    })
}

// ---------------------------------------------------------------------------
// Phase 3 Tests: MessageFormat
// ---------------------------------------------------------------------------

async function testFormatMessage(): Promise<void> {
    await Async.suite("formatMessage", async () => {
        await Async.test("Simple interpolation", async () => {
            const args: MessageArgs = new MessageArgs()
            args.set("name", "Alice")
            const r: string = formatMessage("Hello, {name}!", args, Locale.EN_US)
            Assert.equal(r, "Hello, Alice!")
        })

        await Async.test("Plural: English one", async () => {
            const args: MessageArgs = new MessageArgs()
            args.set("count", 1)
            const r: string = formatMessage(
                "{count} {count, plural, one{item} other{items}}",
                args, Locale.EN_US)
            Assert.equal(r, "1 item")
        })

        await Async.test("Plural: English other", async () => {
            const args: MessageArgs = new MessageArgs()
            args.set("count", 5)
            const r: string = formatMessage(
                "{count} {count, plural, one{item} other{items}}",
                args, Locale.EN_US)
            Assert.equal(r, "5 items")
        })

        await Async.test("Plural: explicit =0", async () => {
            const args: MessageArgs = new MessageArgs()
            args.set("count", 0)
            const r: string = formatMessage(
                "{count, plural, =0{No items} one{One item} other{{count} items}}",
                args, Locale.EN_US)
            Assert.equal(r, "No items")
        })

        await Async.test("Russian plural in message", async () => {
            const args: MessageArgs = new MessageArgs()
            args.set("count", 3)
            const r: string = formatMessage(
                "{count, plural, one{один} few{мало} many{много} other{другое}}",
                args, new Locale("ru"))
            Assert.equal(r, "мало")
        })
    })
}

// ---------------------------------------------------------------------------
// Test entry point
// ---------------------------------------------------------------------------

export async function testI18n(): Promise<void> {
    await Async.suite("i18n", async () => {
        await testLocaleClass()
        await testTextDirection()
        await testLocaleResolution()
        await testLocalizedStringKey()
        await testLocalizedStringsBase()
        await testPluralCategory()
        await testPlural()
        await testFormatNumber()
        await testFormatCurrency()
        await testFormatDate()
        await testFormatMessage()
    })
}
