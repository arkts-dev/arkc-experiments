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

import { DeckConfig, runDataDeck } from "../lib/index"

// The billboard demo: a signage deck that shows off kiosk mode by being one.
// Designed to be read from across an office — one glanceable message per
// slide, dark theme, no footer chrome — with per-slide dwell variation so a
// lingering cover and a quick keys card coexist in one loop. Run it with the
// billboard flag (npm run demo:billboard) and leave it on a TV.
const billboardDeck: DeckConfig = {
    title: "arktsx.preso · Billboard",
    theme: "midnight",
    transition: "fade",
    transitionDurationMs: 600,
    slides: [
        {
            kind: "cover",
            title: "This deck runs itself",
            subtitle: "arktsx.preso · billboard mode",
            kicker: "OFFICE TV · SIGNAGE",
            background: "aurora",
            dwellMs: 12000,
            notes: "Welcome to billboard mode: this presentation auto-advances and loops forever — no presenter, no clicks.",
        },
        {
            kind: "stats",
            title: "No presenter required",
            kicker: "01",
            stats: [
                { value: "8s", label: "default dwell per slide" },
                { value: "∞", label: "loop — last slide wraps to first" },
                { value: "0", label: "clicks needed to keep it running" },
                { value: "1", label: "CLI flag to start it" },
            ],
            dwellMs: 8000,
            notes: "A billboard deck advances whole slides on a dwell timer and wraps the last slide back to the first, forever.",
        },
        {
            kind: "code",
            title: "One flag, any deck",
            kicker: "02",
            language: "sh",
            code: [
                "# any deck entry — interactive preso or packed .preso",
                "CLI_ARGS=\"--billboard 8\" arkts run demo/main.ets",
                "",
                "# per-slide dwell override, right in the deck data",
                "{ kind: \"cover\", ..., dwellMs: 12000 }",
            ].join("\n"),
            dwellMs: 8000,
            notes: "Pass --billboard with an optional dwell in seconds; a slide's own dwellMs overrides the default.",
        },
        {
            kind: "steps",
            title: "The loop",
            kicker: "03",
            steps: [
                { label: "Show", detail: "a whole slide, no fragment stepping" },
                { label: "Wait", detail: "the upcoming slide's dwell (default 8s)" },
                { label: "Advance", detail: "crossfade to the next slide" },
                { label: "Wrap", detail: "last slide returns to the first — forever" },
            ],
            dwellMs: 8000,
            notes: "The player waits out each slide's dwell, advances, and wraps at the end. The A key still pauses and resumes.",
        },
        {
            kind: "bullets",
            title: "Remote control still works",
            kicker: "04",
            items: [
                "A — pause / resume the loop",
                "~ — console: billboard [seconds] retunes the dwell",
                "F — fullscreen toggle",
                "Esc — exit the billboard",
            ],
            dwellMs: 7000,
            notes: "Every presenter key still works on a billboard: A pauses, the console retunes the dwell, F toggles fullscreen. A billboard opens fullscreen on the secondary screen — the TV rather than the operator's own display — and --screen auto|primary|secondary|N overrides that choice on a multi-monitor machine.",
        },
        {
            kind: "quote",
            quote: "A billboard is just a preso with nowhere to be.",
            attribution: "— the player, left unattended",
            dwellMs: 9000,
            notes: "A billboard is just a preso with nowhere to be.",
        },
        {
            kind: "section",
            num: "∞",
            title: "Leave it running",
            subtitle: "arktsx.preso",
            dwellMs: 14000,
            notes: "Leave it running.",
        },
    ],
}

export function main(): void {
    runDataDeck(billboardDeck)
}
