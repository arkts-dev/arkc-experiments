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

import { Color, IconColorLayer, SvgIcons } from "arktsx.ui"
import {
    deckFromData,
    DeckConfig,
    PresentationOptions,
    runPresentationCli,
    slideOf,
    themeByName,
    transitionByName,
} from "../lib/index"
import { EfficiencyGainsFrame, ToolkitSlide } from "./ai-efficiency"

// "Agentic Delivery, Measured" — how AI agents build arkui3, in numbers.
// Every figure is reproducible from the public repo:
//   * PR state + timestamps + comment threads — Gitee API v5, rri_opensource/arkui3
//   * per-PR diff size — the squash commits on master, subject-prefixed with the PR
//     number (e.g. "!1558 ..."), so PR identity and diffstat join exactly (git shortstat)
//   * practices and rationale — docs/second-brain
// Window: 2025-12-10 (first PR) → 2026-09-16. 1,579 PRs filed, 1,388 merged.

// Multi-colour icon chips for the grid slides. The palette is shared with the
// mermaid classDefs so a topic keeps its colour wherever it appears.
const BLUE: Color = Color.rgb(0x1f, 0x6f, 0xeb)
const TEAL: Color = Color.rgb(0x0d, 0x94, 0x88)
const VIOLET: Color = Color.rgb(0x6d, 0x4a, 0xff)
const AMBER: Color = Color.rgb(0xd9, 0x77, 0x06)
const GREEN: Color = Color.rgb(0x16, 0xa3, 0x4a)
const PINK: Color = Color.rgb(0xdb, 0x27, 0x77)
const RED: Color = Color.rgb(0xc4, 0x16, 0x1d)

const ICON_SETTINGS: Array<IconColorLayer> = [{ path: SvgIcons.Settings, color: BLUE }]
const ICON_SHIELD: Array<IconColorLayer> = [{ path: SvgIcons.Shield, color: VIOLET }]
const ICON_CLOCK: Array<IconColorLayer> = [{ path: SvgIcons.Clock, color: AMBER }]
const ICON_SEARCH: Array<IconColorLayer> = [{ path: SvgIcons.Search, color: BLUE }]
const ICON_GUARD: Array<IconColorLayer> = [{ path: SvgIcons.Shield, color: RED }]
const ICON_CHECK: Array<IconColorLayer> = [{ path: SvgIcons.Check, color: GREEN }]
const ICON_EYE: Array<IconColorLayer> = [{ path: SvgIcons.Eye, color: TEAL }]
const ICON_BOLT: Array<IconColorLayer> = [{ path: SvgIcons.LightningBolt, color: AMBER }]
const ICON_MENU: Array<IconColorLayer> = [{ path: SvgIcons.Menu, color: VIOLET }]
const ICON_STAR: Array<IconColorLayer> = [{ path: SvgIcons.Star, color: BLUE }]
const ICON_INFO: Array<IconColorLayer> = [{ path: SvgIcons.Info, color: PINK }]
const ICON_REFRESH: Array<IconColorLayer> = [{ path: SvgIcons.Refresh, color: TEAL }]

// ── Diagrams (mermaid) ──────────────────────────────────────────────────────

const DIAGRAM_DEFENSE: string = `flowchart TB
  E["An agent writes code"] --> L1["1 - Static types: the compiler refuses it"]
  L1 --> L2["2 - Reactivity: a stale read cannot survive"]
  L2 --> L3["3 - Guardrails: theme and structure rules"]
  L3 --> L4["4 - Render diff: the pixels disagree"]
  L4 --> L5["5 - Runtime: the VM will not corrupt memory"]
  L5 --> S["Merged - or fixed in the next 3-8 s loop"]
  icon E Error
  icon L1 Check
  icon L2 LightningBolt
  icon L3 Shield
  icon L4 Eye
  icon L5 Power
  icon S Star
  classDef err fill:#fbe9ea,stroke:#c4161d
  classDef ok fill:#d7f0dd,stroke:#16a34a
  classDef teal fill:#cdf0ec,stroke:#0d9488
  classDef blue fill:#dbe7fb,stroke:#1f6feb
  classDef violet fill:#e7e2fd,stroke:#6d4aff
  classDef amber fill:#fdeccb,stroke:#d97706
  class E err
  class L1 ok
  class L2 teal
  class L3 blue
  class L4 violet
  class L5 amber
  class S ok`

const DIAGRAM_LOOP: string = `flowchart TB
  W["Agent writes .ets source"] --> B["arkts build - 0.5 to 2 s"]
  B --> R["arkts run - no device, no emulator"]
  R --> G["Grasp: screenshot and component tree"]
  G --> Q{"Does it match?"}
  Q -- "no - fix it" --> W
  Q -- "yes" --> S["Ship to four platforms from one tree"]
  icon W Person
  icon B Settings
  icon R Power
  icon G Eye
  icon S Star
  classDef write fill:#dbe7fb,stroke:#1f6feb
  classDef tool fill:#fdeccb,stroke:#d97706
  classDef look fill:#cdf0ec,stroke:#0d9488
  classDef done fill:#d7f0dd,stroke:#16a34a
  class W write
  class B,R tool
  class G,Q look
  class S done`

const DIAGRAM_LANES: string = `flowchart TB
  P["A pull request opens"] --> S{"How many lines changed?"}
  S --> F["Under 50 lines - 0.9 h median"]
  S --> D["Over 2,000 lines - 22.8 h median"]
  F --> F2["Self-service lane: 52.6% of all merges land within 4 h"]
  D --> D2["Deliberation lane: 21.3% take more than a day"]
  icon P ArrowRight
  icon F LightningBolt
  icon D Clock
  icon F2 Check
  icon D2 Shield
  classDef open fill:#fdeccb,stroke:#d97706
  classDef pick fill:#e7e2fd,stroke:#6d4aff
  classDef fast fill:#d7f0dd,stroke:#16a34a
  classDef slow fill:#dbe7fb,stroke:#1f6feb
  class P open
  class S pick
  class F,F2 fast
  class D,D2 slow`

const DIAGRAM_BRAIN: string = `flowchart TB
  Q["An agent has a question"] --> I["Master index - 145 notes, one entry point"]
  I --> N["The single relevant note"]
  N --> L["WikiLinks to its neighbours"]
  L --> C["Code, conventions, anti-patterns"]
  C --> A["A grounded answer in minutes, not hours"]
  icon Q Person
  icon I Menu
  icon N Copy
  icon L Refresh
  icon C Check
  icon A Star
  classDef ask fill:#fdeccb,stroke:#d97706
  classDef walk fill:#cdf0ec,stroke:#0d9488
  classDef land fill:#d7f0dd,stroke:#16a34a
  class Q ask
  class I,N,L walk
  class C,A land`

const DIAGRAM_CODEGEN: string = `flowchart TB
  IDL["221 IDL interface files - the only hand-written surface"] --> GEN["idl2peer generator"]
  GEN --> OUT["lib/generated - hand edits are wiped"]
  OUT --> NAT["C++ native peers"]
  OUT --> FAC["Typed ArkTS facade"]
  OUT --> PLAT["OHOS - Android - iOS - Linux"]
  icon IDL Menu
  icon GEN Settings
  icon OUT Star
  icon NAT Power
  icon FAC Check
  icon PLAT Home
  classDef hand fill:#fdeccb,stroke:#d97706
  classDef gen fill:#dbe7fb,stroke:#1f6feb
  classDef out fill:#cdf0ec,stroke:#0d9488
  class IDL hand
  class GEN gen
  class OUT,NAT,FAC,PLAT out`

const DIAGRAM_REVIEW: string = `flowchart TB
  D["Local diff on the author's machine"] --> A["4 review agents, in parallel"]
  A --> P["Pull request opens already reviewed"]
  P --> CI["CI pipeline starts in about 1.3 minutes"]
  CI --> H["A human decides the interface questions"]
  H --> M["Merged - 3.3 h median open to merge"]
  icon D Copy
  icon A Search
  icon P ArrowRight
  icon CI Refresh
  icon H Person
  icon M Star
  classDef diff fill:#fdeccb,stroke:#d97706
  classDef agent fill:#dbe7fb,stroke:#1f6feb
  classDef end fill:#d7f0dd,stroke:#16a34a
  class D diff
  class A agent
  class P,CI,H,M end`

// S5 (02 · Why it can be fast): the inner-loop timings as a vertical ladder —
// each step keeps its seconds and its bottleneck, the native lane contrasted
// at the bottom. Same numbers as the table it replaces.
const DIAGRAM_TIMING: string = `flowchart TB
  G["Generates .ets source - 1-5 s - model inference"]
  K["arkts build to .abc - 0.5-2 s - static checking"]
  R["arkts run --no-build - 0.2 s - VM startup, first frame"]
  H["Headless render + diff - 0.5 s - GPU-less Skia"]
  L["Full loop, one iteration - 3-8 s"]
  N["Native mobile equivalent - 2-10 min - deploy + instrument"]
  G --> K --> R --> H --> L
  N -.->|120x slower| L
  icon G Person
  icon K Settings
  icon R Power
  icon H Eye
  icon L Refresh
  icon N Error
  classDef gen fill:#dbe7fb,stroke:#1f6feb
  classDef fast fill:#d7f0dd,stroke:#16a34a
  classDef slow fill:#f9dbdb,stroke:#c4161d
  class G gen
  class K,R,H fast
  class L fast
  class N slow`

// S15 (10 · Features land whole): the seven biggest fast PRs as ranked bars —
// width ordering carries the line counts, every bar keeps its exact numbers.
const DIAGRAM_BIGPR: string = `flowchart TB
  A["Basic audio - 102,733 lines - merged in 6.6 h - 21 files"]
  B["Move all UI hosts to haus context - 25,141 lines - 4.0 h - 231 files"]
  C["A2UI billboard improvements - 11,354 lines - 33.0 h - 66 files"]
  D["a2ui browser for phone - 9,669 lines - 2.8 h - 50 files"]
  E["QR code - 9,568 lines - 2.0 h - 49 files"]
  F["Video support - 9,300 lines - 5.0 h - 96 files"]
  X["Counter-case: Android.graphics - 9,593 lines - 501.9 h - 66 files"]
  A --> B --> C --> D --> E --> F
  X -.->|the slow lane| F
  icon A Star
  icon F Check
  icon X Error
  classDef big fill:#d7f0dd,stroke:#16a34a
  classDef slow fill:#f9dbdb,stroke:#c4161d
  class A,B,C,D,E,F big
  class X slow`

// S17 (11 · Agentic review): four agents, each reading the project's own
// standards first, gating the diff at different severities. Gate nodes carry
// severity only — the full "looks for" lists live in the slide notes.
const DIAGRAM_REVIEWERS: string = `flowchart TB
  D["Every diff, before the PR exists"]
  D --> A1["Architecture"]
  D --> A2["Security"]
  D --> A3["Performance"]
  D --> A4["Conventions"]
  A1 -->|"CRITICAL / IMPORTANT"| M["Merged, or fixed in the next loop"]
  A2 -->|"CRITICAL"| M
  A3 -->|"IMPORTANT"| M
  A4 -->|"IMPORTANT"| M
  icon D Copy
  icon A1 Shield
  icon A2 Guard
  icon A3 LightningBolt
  icon A4 Menu
  icon M Check
  classDef agent fill:#dbe7fb,stroke:#1f6feb
  classDef end fill:#d7f0dd,stroke:#16a34a
  class D,M end
  class A1,A2,A3,A4 agent`

// S18 (13 · Review on the wire): who touches PRs on Gitee — shares as slices.
// No pie title: the slide's own header carries it; counts ride the slice
// labels, which the outside placement keeps readable.
const PIE_REVIEW_WIRE: string = `pie showData
  "CI bot · 1,317 PRs · 8,082 comments" : 83.4
  "Humans · 258 PRs · 707 comments" : 16.3
  "Review bot · 33 PRs · 43 comments" : 2.1`

// S6 (03 · Dataset & method): where every signal comes from — public sources
// on the left, the measured signals on the right, coverage riding the edges.
const DIAGRAM_DATASET: string = `flowchart LR
  G["Gitee API v5 · /pulls?state=all"]
  C["PR comments · /pulls/{n}/comments"]
  T["git squash commits on master · e.g. !1558"]
  V["docs/second-brain"]
  W["tracked tree on master"]
  S1["PR state + timestamps"]
  S2["Open to merge latency"]
  S3["Per-PR diff size"]
  S4["Review traffic"]
  S5["Practices and rationale"]
  S6["Generated surface"]
  G -->|"1,579 PRs"| S1
  G -->|"1,388 merged"| S2
  T -->|"1,376 PRs"| S3
  C -->|"1,579 threads"| S4
  V -->|"145 notes · 31,575 lines"| S5
  W -->|"221 IDL files · 4,487 files"| S6
  icon G Search
  icon C Info
  icon T Copy
  icon V Menu
  icon W Settings
  classDef source fill:#dbe7fb,stroke:#1f6feb
  classDef signal fill:#d7f0dd,stroke:#16a34a
  class G,C,T,V,W source
  class S1,S2,S3,S4,S5,S6 signal`

// ── Deck ────────────────────────────────────────────────────────────────────

const deck: DeckConfig = {
    title: "Agentic Delivery, Measured",
    theme: "dense-huawei",
    transition: "fade",
    footer: { brand: "ARKUI3", label: "Gitee · rri_opensource/arkui3" },
    slides: [
        {
            kind: "custom",
            kicker: "Delivery study · 2025-12-10 → 2026-09-16 · Gitee rri_opensource/arkui3",
            title: "Agentic Delivery, Measured",
            nodes: [
                { type: "row", gap: 14, children: [
                    { type: "card", children: [
                        { type: "text", value: "1,579 PRs", size: "title", color: "accent" },
                        { type: "text", value: "1,388 merged · 88%", size: "caption", color: "secondary" },
                    ]},
                    { type: "card", children: [
                        { type: "text", value: "4.97 / day", size: "title", color: "accent" },
                        { type: "text", value: "merges, nine months straight", size: "caption", color: "secondary" },
                    ]},
                    { type: "card", children: [
                        { type: "text", value: "3.3 h median", size: "title", color: "accent" },
                        { type: "text", value: "open → merge · 78.7% < 24 h", size: "caption", color: "secondary" },
                    ]},
                    { type: "card", children: [
                        { type: "text", value: "1.68 M lines", size: "title", color: "accent" },
                        { type: "text", value: "6,049 merged per day", size: "caption", color: "secondary" },
                    ]},
                ]},
                { type: "space", height: 8 },
                { type: "text", value: "1,579 pull requests over 281 days: how AI agents actually build a UI framework", size: "subtitle" },
                { type: "text", value: "measured from the public forge, not from an internal dashboard", size: "subtitle" },
                { type: "space", height: 2 },
                { type: "row", gap: 30, children: [
                    { type: "column", gap: 2, children: [
                        { type: "rich", value: "**1,579 PRs filed** · **1,388 merged (88%)**", size: "body" },
                        { type: "rich", value: "**4.97 merges every day**, sustained for nine months", size: "body" },
                        { type: "rich", value: "**116 PRs** over 1.5 k lines merged inside a single day", size: "body" },
                        { type: "rich", value: "**1.68 M lines merged** · **6,049 per day**", size: "body" },
                    ]},
                    { type: "column", gap: 2, children: [
                        { type: "rich", value: "**3.3 h median** open to merge", size: "body" },
                        { type: "rich", value: "**78.7%** merged within 24 h · **30.1%** within the hour", size: "body" },
                        { type: "rich", value: "Median PR: **7 files**, **267 changed lines**", size: "body" },
                        { type: "rich", value: "**25 authors** · top five carry **64%** of merges", size: "body" },
                    ]},
                ]},
                { type: "space", height: 2 },
                { type: "row", gap: 30, children: [
                    { type: "column", gap: 2, children: [
                        { type: "rich", value: "**4 review agents** run on every diff, before the PR exists", size: "body" },
                        { type: "rich", value: "CI pipeline comment lands **1.3 minutes** after a PR opens", size: "body" },
                        { type: "rich", value: "**221 IDL interfaces** expand to four platform peer sets", size: "body" },
                        { type: "rich", value: "**13 skills** and **13 commands** ship in the repository", size: "body" },
                    ]},
                    { type: "column", gap: 2, children: [
                        { type: "rich", value: "**145 second-brain notes**, 31,575 lines, link-checked in CI", size: "body" },
                        { type: "rich", value: "Headless render diff: **no device, no emulator, no display**", size: "body" },
                        { type: "rich", value: "Loop: write, build, run, look at pixels, decide — **3 to 8 s**", size: "body" },
                        { type: "rich", value: "Every figure reproducible from the public repository", size: "body" },
                        { type: "rich", value: "**1,266** sources · **4,487** files · **1,465** commits · **295** dirs", size: "body" },
                    ]},
                ]},
            ],
        },
        {
            kind: "grid",
            kicker: "01 · The claim under test",
            title: "Three constituents of fast development",
            columns: 3,
            cells: [
                { title: "Tools = land", iconLayers: ICON_SETTINGS, items: ["static ArkTS 1.2 and its compiler", "Panda VM over .abc bytecode", "incremental rebuild in 0.5 to 2 s", "headless runner: no device, no display", "Grasp: screenshot, tree, click, type", "a library per device capability", "camera, audio, video, sqlite, curl, maps", "deterministic, reproducible builds", "one command builds any package", "playground compiles user code in 3 s", "four platforms from one source tree", "give 【speed】"] },
                { title: "Principles = laws", iconLayers: ICON_SHIELD, items: ["sound static types, no any", "@memo reactivity, no stale reads", "package DAG with no cycles", "declare only direct dependencies", "narrow, typed interop seams", "nothing implicit, nothing inferred", "generated code is never hand-edited", "anti-patterns are named and listed", "1,478 lines of coding standards", "review criteria are versioned docs", "the VM is the last safety net", "give 【stability】"] },
                { title: "Process = government", iconLayers: ICON_CLOCK, items: ["sustainable, CI-checked documentation", "4 review agents on every diff", "review runs before the PR exists", "strict CI on every single change", "45 to 80 jobs per pipeline", "tests co-developed with features", "the vault is shared human-agent memory", "skills and commands live in the repo", "CI is driven as a tool, not a web page", "145 notes, link-checked every build", "3.3 h median open to merge", "give 【cadence】"] },
            ],
        },
        {
            kind: "diagram",
            kicker: "02 · The mechanism",
            title: "The whole trick is a loop that closes in seconds",
            subtitle: "Write, build, run, look at the pixels, decide — and go round again",
            source: DIAGRAM_LOOP,
        },
        {
            kind: "diagram",
            kicker: "02 · Why it can be fast",
            title: "The agent inner loop runs in seconds",
            subtitle: "Verification must be as fast as generation — that is the whole design",
            source: DIAGRAM_TIMING,
        },
        {
            kind: "diagram",
            kicker: "03 · Dataset & method",
            title: "Everything here is reproducible from the public repo",
            subtitle: "Public sources on the left, measured signals on the right, coverage on every edge",
            source: DIAGRAM_DATASET,
        },
        {
            kind: "custom",
            kicker: "04 · Reading it honestly",
            title: "Caveats before the numbers",
            subtitle: "A metric that flatters the subject is worthless",
            nodes: [
                { type: "row", gap: 24, children: [
                    { type: "column", gap: 10, children: [
                        { type: "rich", value: "**Line counts include bulk imports:** three import-shaped PRs carry 462,892 lines — 27.6% of the total", size: "body" },
                        { type: "rich", value: "**Merged is not released:** no release tag was correlated, so a merge means integration, not shipping", size: "body" },
                        { type: "rich", value: "**Gitee timestamps are +08:00** — diurnal patterns are the reviewer's clock, not the agent's", size: "body" },
                        { type: "rich", value: "**Agents are invisible in git:** commits are attributed to humans, so the agent share is inferred, never asserted", size: "body" },
                        { type: "rich", value: "**116 PRs are still open and 75 were closed unmerged** — the merged set is a survivor sample", size: "body" },
                        { type: "rich", value: "**Attribution is directional:** no forge records which commits an agent wrote, only which tools were in the loop", size: "body" },
                    ]},
                    { type: "column", gap: 10, children: [
                        { type: "rich", value: "**75 PRs were closed unmerged** rather than superseded — the data says nothing about why", size: "body" },
                        { type: "rich", value: "**No release cadence was mapped:** a merge is integration, and this deck never claims a shipped date", size: "body" },
                        { type: "rich", value: "**Agent-authored lines are counted as human lines** throughout, which understates the effect rather than inflating it", size: "body" },
                        { type: "rich", value: "**Where a figure could be read two ways,** the deck gives the conservative one", size: "body" },
                        { type: "rich", value: "**Every number can be recomputed** from the commands in the deck's own comments", size: "body" },
                    ]},
                ]},
            ],
        },
        {
            kind: "grid",
            kicker: "05 · Headline",
            title: "Nine months of agentic delivery",
            subtitle: "The shape of the whole window, as six boxes",
            columns: 3,
            cells: [
                { title: "1,579 · PRs filed", iconLayers: ICON_SEARCH, items: ["one public repository, 281 days", "2025-12-10 to 2026-09-16", "116 still open, 75 closed unmerged", "every state read from the Gitee API", "no internal dashboards involved", "the merged set is a survivor sample"] },
                { title: "1,388 · merged", iconLayers: ICON_CHECK, items: ["88% of everything filed", "4.97 merges per working day", "median 163 merges a month", "554 in the busiest quarter", "no release-train step pattern", "the slope is a straight line"] },
                { title: "3.28 h · median merge", iconLayers: ICON_CLOCK, items: ["30.1% merge within the hour", "52.6% within four hours", "78.7% within a day", "mean 27.2 h — an 8x gap", "two regimes, not one queue", "p99 is 363 h"] },
                { title: "267 · median lines", iconLayers: ICON_MENU, items: ["median 7 files per PR", "73% change at least 200 lines", "1,218 lines on average", "under 50 lines merges in 0.9 h", "over 2 k lines takes 22.8 h", "a component, not a typo fix"] },
                { title: "1.68 M · lines merged", iconLayers: ICON_STAR, items: ["6,049 lines merged every day", "4,378 excluding three imports", "37% arrives in 116 fast PRs", "largest single PR: 311,993 lines", "27.6% is bulk import", "counted rename-aware from git"] },
                { title: "116 · big and fast", iconLayers: ICON_BOLT, items: ["over 1.5 k lines, merged in a day", "8.4% of all merged PRs", "616,783 lines between them", "Basic audio: 102,733 lines in 6.6 h", "QR code: 9,568 lines in 2.0 h", "because verification is automated"] },
            ],
        },
        {
            kind: "chart",
            kicker: "06 · Turnaround",
            title: "Open to merge is measured in hours, not days",
            subtitle: "PRs merged per open→merge window · cumulative: 30.1% < 1 h · 52.6% < 4 h · 78.7% < 24 h · 97.2% < 7 d · p99 = 363 h",
            chartType: "bar",
            labels: ["<30m", "30–60m", "1–4h", "4–8h", "8–24h", "1–3d", "3–7d", ">7d"],
            showValues: true,
            xAxisName: "Open → merge window",
            yAxisName: "PRs merged (of 1,388)",
            series: [
                { name: "PRs merged", values: [285, 130, 309, 101, 257, 163, 92, 83] },
            ],
        },
        {
            kind: "diagram",
            kicker: "07 · What the distribution means",
            title: "Two lanes, chosen by size",
            subtitle: "The mean is 8× the median — that gap is the whole story, and it is not a queue",
            source: DIAGRAM_LANES,
        },
        {
            kind: "bullets",
            kicker: "07b · Reading the two lanes",
            title: "Review moved upstream — it was not skipped",
            items: [
                "Self-service lane: 30.1% merge within the hour, 52.6% within four — the author's agent did the first pass",
                "Deliberation lane: 21.3% take more than a day — cross-cutting work, native ports, API-shape decisions",
                "Both lanes are legitimate: the slow one is where the interfaces get decided",
                "Conflating them is what makes framework velocity look impossible from the outside",
                "Every number here is open→merge on a public forge, not an internal estimate",
                "The fast lane is not a rubber stamp: 83% of PRs carry a CI verdict before any human looks",
                "The slow lane is not neglect: it is where 335- and 502-hour native ports land",
                "Size predicts the lane, so a team can choose its lane by choosing the shape of the change",
                "The distribution is stable across all nine months, not an artifact of one busy quarter",
                "Nothing in the data distinguishes a weekend from a weekday — the loop never sleeps",
                "And nothing in it shows a review being skipped, only moved",
            ],
        },
        {
            kind: "chart",
            kicker: "08 · Pull-request size",
            title: "The typical PR is a component, not a typo fix",
            subtitle: "PRs merged per changed-lines bucket · median open→merge: <50 → 0.9h · 50–200 → 1.8h · 200–500 → 3.3h · 1k–2k → 6.9h · >2k → 22.8h",
            chartType: "bar",
            labels: ["<50", "50–200", "200–500", "0.5–1k", "1–2k", "2–5k", ">5k"],
            showValues: true,
            xAxisName: "Changed lines per PR",
            yAxisName: "PRs merged (of 1,376)",
            series: [
                { name: "PRs merged", values: [311, 292, 279, 200, 142, 112, 40] },
            ],
        },
        {
            kind: "chart",
            kicker: "09 · Throughput",
            title: "Steady pace, and the units get bigger",
            subtitle: "Daily pace by quarter · lines merged per quarter: 58,838 · 270,298 · 450,926 · 895,560 (median PR: 1,740 · 224 · 236 · 1,073) · full window: 1,376 PRs · 1,675,622 lines",
            chartType: "bar",
            labels: ["2025 Q4", "2026 Q1", "2026 Q2", "2026 Q3"],
            showValues: true,
            xAxisName: "Quarter",
            yAxisName: "Per day (PRs · lines ÷1000)",
            series: [
                { name: "PRs merged per day", values: [0.2, 4.5, 6.1, 4.3] },
                { name: "Lines merged per day, thousands", values: [0.6, 3.0, 5.0, 9.7] },
            ],
        },
        {
            kind: "diagram",
            kicker: "10 · Features land whole",
            title: "116 PRs over 1.5 k lines merged inside a day",
            subtitle: "8.4% of merges, carrying 616,783 lines — 37% of everything merged",
            source: DIAGRAM_BIGPR,
        },
        {
            kind: "grid",
            kicker: "10b · Team efficiency gains",
            title: "AI in OHOS Development: Efficiency gains",
            subtitle: "C-API development · skill based migration · demo apps · agent-verified cycle",
            columns: 4,
            cells: [
                { title: "C-API development and verification", iconLayers: ICON_BOLT, items: [
                    "【3–4×】 speedup development work",
                    "Template-based 【batch generation】",
                    "【Automated review】 cuts rework",
                    "Accelerated 【CI / test】 loops",
                    " ",
                    "2000+ API covered",
                ] },
                { title: "Skill based development", iconLayers: ICON_MENU, items: [
                    "NDK → 【C-API】 for 20 components",
                    "Classic effort: 【man-months】",
                    "With AI skills: 【weeks】",
                    "AI skills merged into 【ACE master】",
                    " ",
                    "ACE master has our skills",
                ] },
                { title: "Demo app development", iconLayers: ICON_STAR, items: [
                    "Demo apps are 【inevitable cost】",
                    "a demo shows the 【real effect】",
                    "Cost cut from 【days → almost zero】",
                    "Saving across 【all new APIs】",
                    " ",
                    "Valuable for ACE 100+ components",
                ] },
                { title: "Cycle on the build machine", iconLayers: ICON_EYE, items: [
                    "GRASP: 【hands & eyes】 for agents",
                    "Previewer + 【Emulator (Qemu)】",
                    "Design, develop, 【verify by agent】",
                    "Engineers focus on 【product value】",
                    " ",
                    "visual tests · OHOS 1.1",
                ] },
            ],
        },
        {
            kind: "grid",
            kicker: "10c · AI toolkit in production",
            title: "AI in OHOS Development: AI toolkit in production",
            subtitle: "built and used by the team · everything for OHOS production",
            columns: 3,
            cells: [
                { title: "Test auto-fix", iconLayers: ICON_CHECK, items: [
                    "Skill 【capi-test-fixer】",
                    "Auto-fixes 【failed ACE engine】 tests",
                    "Cuts routine test maintenance",
                    " ",
                    "Status: 【merged to master】",
                ] },
                { title: "Native UT generation", iconLayers: ICON_SHIELD, items: [
                    "Skill 【capi-test-naming-verifier】",
                    "regenerate_ut.sh — 【UT regeneration】",
                    "One naming template for all C API unit tests",
                    " ",
                    "Status: 【merged to master】",
                ] },
                { title: "OHOS GenUI Card", iconLayers: ICON_STAR, items: [
                    "OHOS launcher cards — 【fully A2UI generatable】",
                    "【Interactive】 · OHOS 【GenUI engine】 support",
                    "Easy verification of 【content & behaviour】",
                    "Engineers focus on 【product value】",
                ] },
                { title: "Visual tests framework", iconLayers: ICON_EYE, items: [
                    "Designed & implemented for 【OHOS 1.1】",
                    "【Feasibility fully proved】 in production",
                    "【Real renderer tests】 with quick execution",
                    "Agent verifies 【real rendering】 in app code",
                ] },
                { title: "XTS regression tool", iconLayers: ICON_SEARCH, items: [
                    "【xts_compare】 — made with AI",
                    "Runs XTS · finds regressions automatically",
                    "Speeds up 【generated-code verification】",
                    " ",
                    "Used in 【OHOS 1.2 delivery】",
                ] },
                { title: "E2E test generator", iconLayers: ICON_CHECK, items: [
                    "【Attribute-based】 tests for ArkUI components",
                    "Generator + runner — 【made with AI】",
                    "Tests exercise component APIs 【end to end】",
                    " ",
                    "Used in 【OHOS 1.2 delivery】",
                ] },
            ],
            notes: "Team AI tools in production. Links: capi-test-fixer https://gitcode.com/openharmony/arkui_ace_engine/tree/master/.claude/skills/capi-test-fixer ; capi-test-naming-verifier https://gitcode.com/openharmony/arkui_ace_engine/tree/master/.claude/skills/capi-test-naming-verifier ; regenerate_ut.sh https://gitcode.com/openharmony/arkui_ace_engine/blob/master/test/unittest/capi/regenerate_ut.sh ; xts_compare https://gitcode.com/ilyaerokhin/arkui_utils/tree/master/xts_compare ; e2e testing https://gitee.com/maksimovnikita/e2e_testing/blob/master/docs/ARCHITECTURE.md",
        },
        {
            kind: "diagram",
            kicker: "11 · Agentic review",
            title: "Review is an agent team, not a queue",
            subtitle: "Four agents, launched in parallel, each reading the project's own standards first",
            source: DIAGRAM_REVIEWERS,
            notes: "Gates: Architecture — CRITICAL / IMPORTANT: dependency direction, package boundaries, facade pattern, import rules. Security — CRITICAL: credential leaks, input validation, path traversal, memory safety. Performance — IMPORTANT: @memo anti-patterns, hot-path allocation, reactivity traps. Conventions — IMPORTANT: license headers, naming, import order, null assertions, OSS notices.",
        },
        {
            kind: "grid",
            kicker: "12 · Review mechanics",
            title: "The inversion that buys the speed",
            columns: 3,
            cells: [
                { title: "Review runs pre-PR", iconLayers: ICON_SEARCH, items: ["【/review-self】 on the local diff", "one command, no branch needed", "four agents launched in parallel", "criteria read from the second brain", "the PR opens already reviewed", "【/review-pr】 for any open PR", "【/review-prs】 sweeps the whole queue", "【/review-watch】 polls a live PR", "re-review reads only the new commits", "each comment names the commit it saw", "the argument happens before the push", "so the forge stays quiet"] },
                { title: "Always-flagged", iconLayers: ICON_GUARD, items: ["state captured in a @memo closure", "I/O or work inside a @memo body", "children built in a loop, no keys", "forbidden runtime imports", "credential leaks in the diff", "path traversal in file handling", "command injection in scripts", "stdio:inherit leaking secrets", "missing Apache-2.0 headers", "missing OSS-notice manifest entry", "duplicate skills or commands", "every one is machine-checkable"] },
                { title: "Severity model", iconLayers: ICON_CHECK, items: ["【CRITICAL】 must fix before merge", "bugs, exploits, broken reactivity", "【IMPORTANT】 should fix", "architecture, performance, convention", "【SUGGESTION】 discretionary", "naming, style, future-proofing", "a clean review approves the PR", "the bot does not only comment", "the reviewer may also be wrong", "push back with evidence, not deference", "only 16% of PRs need a human remark", "the rest never reach a queue"] },
            ],
        },
        {
            kind: "diagram",
            kicker: "13 · Review on the wire",
            title: "What actually appears on Gitee",
            subtitle: "Share of 1,579 PRs touched · the label-on-forge bot is a backstop, not the primary gate",
            source: PIE_REVIEW_WIRE,
            notes: "Median PR-open to CI comment: 1.3 minutes. Median PR-open to first bot review: 6.1 hours.",
        },
        {
            kind: "diagram",
            kicker: "14 · Why it works",
            title: "Five layers catch the agent before a human has to",
            subtitle: "Cheapest layer first — an agent error should die at layer 1, not in production",
            source: DIAGRAM_DEFENSE,
        },
        {
            kind: "diagram",
            kicker: "15 · Review as a pipeline",
            title: "Agents review the diff, CI gates the merge",
            subtitle: "Four agents read the diff before it is pushed; CI then gates the merge in about 1.3 minutes",
            source: DIAGRAM_REVIEW,
        },
        {
            kind: "diagram",
            kicker: "16 · Codegen for interop",
            title: "Interop is generated, never hand-written",
            subtitle: "221 IDL interfaces expand into native peers for four platforms",
            source: DIAGRAM_CODEGEN,
        },
        {
            kind: "grid",
            kicker: "17 · Three more generated surfaces",
            title: "The agent emits a narrow input, a generator expands it",
            columns: 3,
            cells: [
                { title: "Tersel · UI DSL", iconLayers: ICON_EYE, items: ["the DSL the model actually emits", "parent-first, statement by statement", "one statement = 【one message】", "the skeleton paints on statement one", "each statement is complete and valid", "half-tokens never reach a renderer", "stream at the message boundary", "never at the token boundary", "code, not JSON, for the model", "the client renders as it arrives", "the commit unit is a statement", "median merge 【6.0 h】"] },
                { title: "ArkTS assembler", iconLayers: ICON_BOLT, items: ["emits .abc at 【runtime】", "inside a running program", "no external compiler in the loop", "308 opcodes, one typed method each", "the ISA table is itself generated", "from a pinned isa.h header", "load the bytes from memory", "call the result reflectively", "the generator is generated", "the foundation for hot reload", "and for dynamic code loading", "build the IR, emit, execute"] },
                { title: "A2UI · JSON protocol", iconLayers: ICON_MENU, items: ["UI as a wire protocol", "144 PRs, 134,808 lines", "extracted into its own package", "layout, display, input, infra", "wraps core framework primitives", "renderer, parser, surface manager", "dynamic values and action dispatch", "catalog options per surface", "stream processor for deltas", "renders LLM-authored UI live", "the layer the chat app speaks", "and the one ToP fills in parallel"] },
            ],
        },
        {
            kind: "grid",
            kicker: "18 · The agent's environment",
            title: "An IDE for agents, checked into the repository",
            columns: 3,
            cells: [
                { title: "13 skills · 13 commands", iconLayers: ICON_STAR, items: ["grasp — screenshot, tree, click", "nexus-ci — operate the build farm", "publish-sdk — ship to Nexus", "create-app — scaffold a project", "/review-self, /review-pr, /review-prs", "/poke-ci, /check-ci, /retry-ci", "/perf-report, /send-file, /recv-file", "domain knowledge as 【one call】", "no shell wrappers to rediscover", "skills are the agent's IDE plugins", "grasp drives Linux, OHOS, Android", "the agent learns once, debugs anywhere"] },
                { title: "Second brain", iconLayers: ICON_INFO, items: ["【145 notes】 · 31,575 lines", "the shared memory of humans and agents", "architecture, components, workflow", "records why, not just what", "WikiLinks between related concepts", "explicit lookup order, no bulk reads", "start at the master index, always", "update triggers are a table", "new component ⇒ registry entry", "new package ⇒ note + dependency graph", "link-checked by CI on every build", "RAG-ready without transformation"] },
                { title: "Haus · Smarty · ToP", iconLayers: ICON_REFRESH, items: ["the agent authors a 【build DAG】", "a build is a memo call-graph", "inputs are mutable state", "changes recompute only what moved", "durable state in versioned SQLite", "Smarty turns a prompt into that DAG", "and streams artifacts back as A2UI", "ToP generates a UI as a tree of prompts", "the skeleton lands first", "each region expands in parallel", "placeholder now, validated deltas after", "the process and the product rhyme"] },
            ],
        },
        {
            kind: "diagram",
            kicker: "18b · How the knowledge is walked",
            title: "The vault is a graph the agent can traverse",
            subtitle: "145 notes, WikiLinked, with an explicit lookup order that forbids bulk reading",
            source: DIAGRAM_BRAIN,
        },
        {
            kind: "bullets",
            kicker: "19 · Conclusions",
            title: "What produced the speed — and what did not",
            items: [
                "Move review upstream of the PR: the four-agent pass on the local diff is what holds the merge lane at 3.3 h",
                "Make verification cheaper than generation: a 1.3-minute CI kickoff is what makes large PRs safe to merge",
                "Give agents narrow typed inputs — IDL, DSLs, JSON protocols — rather than asking for the expanded form",
                "Validate the documentation in CI; undocumented architecture decays within weeks at this merge rate",
                "Not transferable for free: human attention is still scarce (top five authors do 64% of merges)",
                "Velocity shows up as size, not count — throughput held at ~5 PRs/day while median PR size grew 4×",
                "Long poles stay long: Android.graphics took 502 h and image-map 335 h regardless of tooling",
                "The vault is the multiplier: an agent with stale context is only a faster way to make a mess",
                "Every rule in this deck is enforced somewhere — a compiler, a test, a review agent or CI",
                "If a rule is not enforced by a machine, treat it as a suggestion, not a standard",
            ],
        },
        {
            kind: "custom",
            kicker: "20 · The arithmetic",
            title: "One page to take away",
            nodes: [
                { type: "space", height: 10 },
                { type: "row", gap: 12, children: [
                    { type: "card", children: [
                        { type: "text", value: "281 days", size: "title", color: "accent" },
                        { type: "text", value: "Window", size: "caption", color: "muted" },
                        { type: "text", value: "2025-12-10 → 2026-09-16", size: "caption" },
                    ]},
                    { type: "card", children: [
                        { type: "text", value: "1,579 / 1,388", size: "title", color: "accent" },
                        { type: "text", value: "PRs filed / merged", size: "caption", color: "muted" },
                        { type: "text", value: "116 open · 75 closed unmerged", size: "caption" },
                    ]},
                    { type: "card", children: [
                        { type: "text", value: "3.28 h", size: "title", color: "accent" },
                        { type: "text", value: "Median open → merge", size: "caption", color: "muted" },
                        { type: "text", value: "78.7% within 24 h · 30.1% within 1 h", size: "caption" },
                    ]},
                ]},
                { type: "row", gap: 12, children: [
                    { type: "card", children: [
                        { type: "text", value: "267 lines", size: "title", color: "accent" },
                        { type: "text", value: "Median PR", size: "caption", color: "muted" },
                        { type: "text", value: "7 files per PR", size: "caption" },
                    ]},
                    { type: "card", children: [
                        { type: "text", value: "116 PRs", size: "title", color: "accent" },
                        { type: "text", value: "Big and fast (≥ 1.5 k lines, < 24 h)", size: "caption", color: "muted" },
                        { type: "text", value: "616,783 lines between them", size: "caption" },
                    ]},
                    { type: "card", children: [
                        { type: "text", value: "6,049 / day", size: "title", color: "accent" },
                        { type: "text", value: "Lines merged per day", size: "caption", color: "muted" },
                        { type: "text", value: "4,378 excluding top-3 bulk imports", size: "caption" },
                    ]},
                ]},
                { type: "row", gap: 12, children: [
                    { type: "card", children: [
                        { type: "text", value: "4 agents", size: "title", color: "accent" },
                        { type: "text", value: "Review agents per diff", size: "caption", color: "muted" },
                        { type: "text", value: "run pre-PR, not post-PR", size: "caption" },
                    ]},
                    { type: "card", children: [
                        { type: "text", value: "221", size: "title", color: "accent" },
                        { type: "text", value: "IDL interfaces generated", size: "caption", color: "muted" },
                        { type: "text", value: "across 4 platforms", size: "caption" },
                    ]},
                    { type: "card", children: [
                        { type: "text", value: "145 notes", size: "title", color: "accent" },
                        { type: "text", value: "Knowledge base the agent reads", size: "caption", color: "muted" },
                        { type: "text", value: "31,575 lines", size: "caption" },
                    ]},
                    { type: "card", children: [
                        { type: "text", value: "25 authors", size: "title", color: "accent" },
                        { type: "text", value: "Distinct committers", size: "caption", color: "muted" },
                        { type: "text", value: "top five = 64% of merges", size: "caption" },
                    ]},
                ]},
            ],
        },
        {
            kind: "custom",
            kicker: "21 · What it ships",
            title: "One codebase, four platforms, and an agent that can see it",
            nodes: [
                { type: "row", gap: 36, children: [
                    { type: "column", gap: 10, children: [
                        { type: "text", value: "1,266 ArkTS sources compile to .abc bytecode in under two seconds", size: "body" },
                        { type: "text", value: "221 IDL interfaces expand into OHOS, Android, iOS and Linux native peers", size: "body" },
                        { type: "text", value: "Headless render diff catches visual regressions with no device and no display", size: "body" },
                        { type: "text", value: "13 skills and 13 commands ship in the repo, so the agent needs no shell glue", size: "body" },
                        { type: "text", value: "145 notes of second brain are the review criteria, the onboarding and the RAG corpus", size: "body" },
                        { type: "text", value: "One 45-to-80 job CI pipeline gates every merge, run from the chat", size: "body" },
                        { type: "text", value: " ", size: "caption" },
                        { type: "text", value: "Rendered, verified, merged — median 3.3 hours.", size: "subtitle" },
                    ]},
                    { type: "image", src: "demo/assets/tilecard-phone.png", width: 196, height: 398, caption: "Layout demo, rendered by the framework" },
                    { type: "image", src: "demo/arkui3-qr.png", width: 168, height: 168, caption: "gitee.com/rri_opensource/arkui3" },
                ]},
            ],
        },
    ],
}

export function main(): void {
    // The team's own efficiency story rides in as two authored slides from
    // ai-efficiency.ets, replacing the colleague's data-deck grids by title
    // match — index-independent, so his kicker sequence (… 10b, 10c, 11 …)
    // and every other slide's index stay exactly as he built them:
    //   "AI in OHOS Development: Efficiency gains"       → pillar frame
    //   "AI in OHOS Development: AI toolkit in production" → three-pillar toolkit
    const built = deckFromData(deck)
    for (let i: int = 0; i < built.slides.length; i++) {
        const title = built.slides[i].title
        if (title === "AI in OHOS Development: Efficiency gains") {
            built.slides[i] = slideOf(
                built.slides[i].id,
                title,
                EfficiencyGainsFrame,
                0,
                built.slides[i].notes)
        }
        if (title === "AI in OHOS Development: AI toolkit in production") {
            built.slides[i] = slideOf(
                built.slides[i].id,
                title,
                ToolkitSlide,
                0,
                built.slides[i].notes)
        }
    }
    runPresentationCli(built, presentationOptions())
}

/** The options `runDataDeck` would have derived from the config, kept identical. */
function presentationOptions(): PresentationOptions {
    const options: PresentationOptions = {
        theme: themeByName(deck.theme ?? "midnight"),
        transition: transitionByName(deck.transition ?? "fade"),
        transitionDurationMs: deck.transitionDurationMs ?? 300,
    }
    return options
}
