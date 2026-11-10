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

// The theme-seeding half of the improvement procedure: a program's topic names
// a Material seed accent, and the seed is spliced into the source as a
// `ui.Theme(accent: …)` wrapper so the renderer re-themes the whole view from it.

/** A domain and the accent that names it. */
interface TopicAccent {
    keywords: string[]
    accent: string
}

// A saturated seed per domain. Only its hue + chroma survive into the derived
// palette (`atTone` re-resolves them at the M3 tones), so the seed's own
// lightness is irrelevant; the hues are the M3 reference families.
const TOPIC_ACCENTS: TopicAccent[] = [
    { keywords: ["music", "audio", "player", "song", "podcast", "radio", "playlist", "now playing"], accent: "#7C4DFF" },
    { keywords: ["cart", "shop", "shopping", "store", "checkout", "order", "buy", "price", "basket"], accent: "#FF6D00" },
    { keywords: ["activity", "fitness", "steps", "health", "workout", "stats", "run", "calorie", "distance", "goal"], accent: "#00A152" },
    { keywords: ["inbox", "message", "chat", "mail", "email", "letter"], accent: "#2979FF" },
    { keywords: ["settings", "profile", "account", "preferences"], accent: "#007DFF" },
    { keywords: ["plant", "garden", "water", "watering"], accent: "#2E7D32" },
    { keywords: ["food", "recipe", "cook", "meal", "restaurant", "menu", "grocery"], accent: "#E64A19" },
    { keywords: ["finance", "budget", "money", "bank", "expense", "bill", "payment", "saving"], accent: "#00897B" },
    { keywords: ["weather", "forecast", "temperature", "rain", "snow"], accent: "#0288D1" },
    { keywords: ["calendar", "schedule", "task", "todo", "reminder", "event", "plan"], accent: "#3949AB" },
    { keywords: ["travel", "transit", "transport", "route", "map", "directions", "ticket", "flight", "trip"], accent: "#00ACC1" },
]

/** The brand blue, kept as the fallback for a topic none of the domains names. */
export const DEFAULT_TOPIC_ACCENT: string = "#007DFF"

/**
 * The seed accent for a program: the first domain word found in `text`, or the
 * brand blue when none matches. The matching is a case-insensitive substring
 * scan, so an app idea ("a music player …") and a bare name ("music") both land.
 */
export function topicAccentOf(text: string): string {
    const haystack = text.toLowerCase()
    for (let i = 0; i < TOPIC_ACCENTS.length; i++) {
        const keywords = TOPIC_ACCENTS[i].keywords
        for (let j = 0; j < keywords.length; j++) {
            if (haystack.indexOf(keywords[j]) >= 0) {
                return TOPIC_ACCENTS[i].accent
            }
        }
    }
    return DEFAULT_TOPIC_ACCENT
}

/** The floor a seed's chroma must clear to be worth theming from. */
export const SEED_MIN_CHROMA: int = 32

/**
 * Extract a seed from a model's reply: the first `#RRGGBB` (or a bare `RRGGBB`,
 * case-insensitive) found, normalised to `#RRGGBB`. Returns "" when the reply
 * carries no six-digit hex. A longer run — `#RRGGBBAA` — yields its first six
 * digits, which is the colour.
 */
export function parseSeedColor(text: string): string {
    const s = text.trim()
    // A '#' names the colour directly: read six hex digits straight after it.
    for (let i = 0; i < s.length; i++) {
        if (s.charCodeAt(i) === 35 && i + 6 < s.length) { // '#'
            if (isHexRun(s, i + 1, 6)) {
                return "#" + s.substring(i + 1, i + 7).toUpperCase()
            }
        }
    }
    // No '#' — the first run of six hex digits anywhere in the reply.
    for (let i = 0; i + 6 <= s.length; i++) {
        if (isHexRun(s, i, 6)) {
            return "#" + s.substring(i, i + 6).toUpperCase()
        }
    }
    return ""
}

/**
 * The seed if `text` names a colour worth theming from, else "". Worth seeding
 * means a real six-digit hex whose chroma (max − min channel) clears
 * [[SEED_MIN_CHROMA]]: only hue + chroma survive into the derived palette
 * (`atTone` re-resolves lightness), so a near-neutral answer — gray, black,
 * white — would produce a washed-out tonal palette and is rejected.
 */
export function goodSeedOf(text: string): string {
    const seed = parseSeedColor(text)
    if (seed.length === 0) {
        return ""
    }
    const r = channelOf(seed, 1)
    const g = channelOf(seed, 3)
    const b = channelOf(seed, 5)
    let max = r
    if (g > max) { max = g }
    if (b > max) { max = b }
    let min = r
    if (g < min) { min = g }
    if (b < min) { min = b }
    if (max - min < SEED_MIN_CHROMA) {
        return ""
    }
    return seed
}

function isHexRun(s: string, start: int, n: int): boolean {
    for (let k = 0; k < n; k++) {
        if (!isHexDigit(s.charCodeAt(start + k))) {
            return false
        }
    }
    return true
}

function isHexDigit(c: int): boolean {
    return (c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102)
}

function channelOf(seed: string, i: int): int {
    return hexValue(seed.charCodeAt(i)) * 16 + hexValue(seed.charCodeAt(i + 1))
}

function hexValue(c: int): int {
    if (c >= 48 && c <= 57) { // '0'-'9'
        return c - 48
    }
    if (c >= 65 && c <= 70) { // 'A'-'F'
        return c - 65 + 10
    }
    return c - 97 + 10 // 'a'-'f'
}

/**
 * Wrap the root view's body in `ui.Theme(accent: …) { … }`, or replace the accent
 * of an existing wrapper. The root is the last `export view` (the language has
 * exactly one), so the wrapper is spliced around its body and everything after —
 * state and update blocks — is left alone. A source that already carries a
 * `ui.Theme(accent: "…")` is re-seeded to `accent` rather than wrapped twice.
 */
export function wrapRootWithTheme(source: string, accent: string): string {
    const marker = 'ui.Theme(accent: "'
    const existing = source.indexOf(marker)
    if (existing >= 0) {
        const valueStart = existing + marker.length
        const valueEnd = source.indexOf('"', valueStart)
        if (valueEnd >= 0) {
            return source.substring(0, valueStart) + accent + source.substring(valueEnd)
        }
        return source
    }
    const root = source.lastIndexOf("export view")
    if (root < 0) {
        return source
    }
    const open = source.indexOf("{", root)
    if (open < 0) {
        return source
    }
    const close = matchingBrace(source, open)
    if (close < 0) {
        return source
    }
    return source.substring(0, open + 1) +
        "\n  ui.Theme(accent: \"" + accent + "\") {" +
        source.substring(open + 1, close) +
        "\n  }" +
        source.substring(close)
}

/**
 * The index of the `}` that closes the brace opened at `open`, skipping string
 * literals and `//` / `* *` comments. -1 when the braces do not balance. The same
 * discipline as the parser's `logicLineEnd`, so a `{` inside a style JSON string
 * or a comment is not mistaken for a block edge.
 */
function matchingBrace(source: string, open: int): int {
    let depth = 0
    let i = open
    let inLine = false
    let inBlock = false
    let inString = false
    while (i < source.length) {
        const c = source.charCodeAt(i)
        if (inLine) {
            if (c === 10) { // '\n'
                inLine = false
            }
            i++
            continue
        }
        if (inBlock) {
            if (c === 42 && i + 1 < source.length && source.charCodeAt(i + 1) === 47) { // */
                inBlock = false
                i++
            }
            i++
            continue
        }
        if (inString) {
            if (c === 92) { // '\\'
                i += 2
                continue
            }
            if (c === 34) { // '"'
                inString = false
            }
            i++
            continue
        }
        if (c === 47) { // '/'
            if (i + 1 < source.length) {
                const next = source.charCodeAt(i + 1)
                if (next === 47) { // '//'
                    inLine = true
                    i += 2
                    continue
                }
                if (next === 42) { // '/*'
                    inBlock = true
                    i += 2
                    continue
                }
            }
        }
        if (c === 34) { // '"'
            inString = true
        } else if (c === 123) { // '{'
            depth++
        } else if (c === 125) { // '}'
            depth--
            if (depth === 0) {
                return i
            }
        }
        i++
    }
    return -1
}
