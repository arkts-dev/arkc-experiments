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

import { memo } from "arkui.incremental.runtime.annotations"
import { RepeatByArray } from "arkui.incremental.runtime"
import { FontStyle } from "arktsx.graphics"
import { Column, Container, getGraspProxyEnv, indents, RoundedCorners, Row, SizePolicy, stroke, SvgIcons, Text, VerticalAlignment } from "arktsx.ui"
import {
    Code,
    CodeColumns,
    CodeWithNotes,
    CoverSlide,
    currentSlideTheme,
    deckOf,
    DenseArticle,
    DenseBody,
    DenseColumns,
    DenseFigure,
    DenseFlow,
    DenseNote,
    DenseSection,
    DenseSlide,
    DENSE_HUAWEI_THEME,
    Diagram,
    DiagramFigure,
    DiagramScenesFigure,
    HighlightedText,
    HighlightedTextMode,
    PresoDeck,
    QuoteSlide,
    runPresentationCli,
    slideOf,
    SLIDE_WIDE,
    SlideTransitionKind,
    TableSlide,
    TextGrid,
    TextGridCell,
} from "../lib/index"

// ────────────────────────────────────────────────────────────────────────────
// Mini Apps on OpenHarmony — a dense system-design deck.
//
// The model: a trusted host process (launcher + voice assistant) spawns each
// mini-app into its own hardened, lowered-privilege process (seccomp + namespaces,
// the way Linux sandboxes a renderer). Host and applet talk only over a stable,
// capability-tagged wire protocol; each applet is a pure actor; rendering is
// composed from serialized draw-ops (a SkPicture-like display list), never raw
// pixels. Dense Huawei style: a masthead title bar over "articles" and "figures".
// ────────────────────────────────────────────────────────────────────────────

// ── Figures (mermaid sources) ───────────────────────────────────────────────

const HOST_MODEL_SOURCE: string = `flowchart LR
    Host["Host · launcher + assistant"]
    A["Mini-app A"]
    B["Mini-app B"]
    C["Mini-app C"]
    N["Mini-app … N"]
    Host <--> A
    Host <--> B
    Host <--> C
    Host <--> N
    icon Host Home
    icon A MusicNotes #2166D1
    icon B ShoppingCart #2E7D32
    icon C Calendar #E8710A
    icon N Star #7B1FA2`

const ACTOR_SOURCE: string = `sequenceDiagram
    participant H as Host · supervisor
    participant M as Mini-app actor
    icon H Home
    icon M Person
    H->>M: message (input or rpc)
    M->>M: behavior(state, msg)
    M-->>H: reply (render or result)
    H-->>M: restart on failure`

const SANDBOX_SOURCE: string = `flowchart LR
    App["Mini-app code"] --> Filter["syscall filter"]
    Filter --> NS["namespaces + chroot"]
    NS --> Caps["capability set"]
    Caps --> Kernel["host kernel"]
    icon App Person
    icon Filter Search
    icon NS Lock
    icon Caps Settings
    icon Kernel Home`

const COMPOSITION_SOURCE: string = `flowchart LR
    App["Mini-app"] --> Pic["serialize"]
    Pic --> Host["Host"]
    Host --> Raster["raster"]
    Raster --> Display["display"]
    icon App Person
    icon Pic Copy
    icon Host Home
    icon Raster LightningBolt
    icon Display Mirror`

const ENTRY_SOURCE: string = `flowchart LR
    Scan["QR · nearby"] --> Resolve["host resolves"]
    Voice["voice intent"] --> Resolve
    Link["deep link · share"] --> Resolve
    Resolve --> App["applet"]
    App --> Reply["reply to invoker"]
    icon Scan Search
    icon Voice Microphone
    icon Link ArrowRight
    icon Resolve Home
    icon App Person
    icon Reply Check`

// ── Data (grids / tables) ───────────────────────────────────────────────────

const WHY_CELLS: Array<TextGridCell> = [
    { title: "Crash containment", icon: SvgIcons.Error, items: [
        "One crash stays in 【one process】",
        "Host and peers keep running",
        "The host restarts the victim",
        "A fault is 【contained, not cascaded】",
    ] },
    { title: "Privilege separation", icon: SvgIcons.Lock, items: [
        "Mini-apps run with 【fewer rights】",
        "Syscalls, files, net — filtered",
        "The host holds the keys",
        "【seccomp + namespaces】 shrink the surface",
    ] },
    { title: "Resource accounting", icon: SvgIcons.Thermometer, items: [
        "Per-process 【memory & CPU caps】",
        "A runaway applet is throttled",
        "Budgets enforced by the kernel",
        "【cgroups】 meter every applet",
    ] },
    { title: "Policy enforcement", icon: SvgIcons.Settings, items: [
        "One place to 【grant and revoke】",
        "No ambient authority leaks in",
        "An audit log per capability",
        "【Least privilege】 by default",
    ] },
]

const ENGINE_CELLS: Array<TextGridCell> = [
    { title: "DEAL evaluator", icon: SvgIcons.Clock, items: [
        "【.dealui】 source parsed by the host",
        "No JIT, no codegen — 【deterministic】",
        "Smallest TCB: parser + evaluator",
    ] },
    { title: "JIT", icon: SvgIcons.LightningBolt, items: [
        "Hot paths to 【native】 code",
        "Peak speed, but 【code-cache RAM】",
        "【Codegen + cache】 enlarge the surface",
    ] },
    { title: "Native + sandbox", icon: SvgIcons.Lock, items: [
        "【AOT】, then dropped into a sandbox",
        "Syscall filter + 【capability set】",
        "Largest TCB, but 【fastest】 execution",
    ] },
]

const BYTECODE_SOURCE: string = `// dist.miniapp
// format: deal-ui v1
// engine: deal-evaluator | jit | native
view: main.dealui
state: {}`

const RUNTIME_CELLS: Array<TextGridCell> = [
    { title: "Security model", icon: SvgIcons.Lock, items: [
        "DEAL evaluator: 【parser + type-checker】 = TCB",
        "JIT trusts 【codegen + cache】 — larger surface",
        "Native trusts only 【syscall filter + kernel】",
    ] },
    { title: "Distribution", icon: SvgIcons.Clock, items: [
        "【.dealui source】 → the host parses and renders",
        "【Signed】 package, 【versioned】 manifest",
        "The manifest declares which engine it needs",
    ] },
    { title: "Performance", icon: SvgIcons.LightningBolt, items: [
        "DEAL: fast cold start, 【no compile step】",
        "JIT hot paths for performance-critical applets",
        "All engines 【capped by the kernel】 — cgroups",
    ] },
]

const CAPABILITY_CELLS: Array<TextGridCell> = [
    { title: "Contacts", icon: SvgIcons.Person, items: ["Read-only, 【user-granted】", "Never raw, always filtered"] },
    { title: "Microphone", icon: SvgIcons.Microphone, items: ["【Explicit】 capture session", "Host shows a live indicator"] },
    { title: "Camera", icon: SvgIcons.SwapCamera, items: ["【Session-scoped】 capture", "Frames leave as draw ops"] },
    { title: "Location", icon: SvgIcons.Search, items: ["【Coarse】 by default", "Exact only with consent"] },
    { title: "Storage", icon: SvgIcons.Save, items: ["【Scoped】 per applet", "No global filesystem view"] },
    { title: "Network", icon: SvgIcons.ArrowRight, items: ["【Host-mediated】 only", "No raw sockets; pushes via host"] },
    { title: "Telephony", icon: SvgIcons.Phone, items: ["No raw 【phone】 access", "Send/read via host intents"] },
    { title: "Calendar", icon: SvgIcons.Calendar, items: ["【Delegated】 reads", "User approves each scope"] },
]

const IDENTITY_CELLS: Array<TextGridCell> = [
    { title: "Signing", icon: SvgIcons.Lock, items: [
        "Per-developer 【key】 signs it",
        "Host 【verifies】 install & update",
        "Grants bind to the 【signer】",
        "Revoked key 【kills】 its applets",
    ] },
    { title: "Distribution", icon: SvgIcons.ShoppingCart, items: [
        "【manifest + signature】 = package",
        "Store or 【host push】, never raw code",
        "Updates are 【versioned, atomic】",
        "【Sideload】 gated by explicit user trust",
    ] },
    { title: "EULA treatment", icon: SvgIcons.Info, items: [
        "Each applet ships 【its own terms】",
        "Consent at install, again on 【change】",
        "Liability follows the 【signer】",
        "Consent proof is 【host-signed】, not applet-held",
    ] },
]

const PII_CELLS: Array<TextGridCell> = [
    { title: "Coarse, not exact", icon: SvgIcons.Search, items: ["【Fuzz】 location and time", "City, not coordinates", "Bucket ages and IDs"] },
    { title: "Hashed identities", icon: SvgIcons.Person, items: ["【Per-applet】 salted hash", "No global device ID", "Rotate on uninstall"] },
    { title: "Purpose limits", icon: SvgIcons.Check, items: ["Each grant names a 【purpose】", "Used for that, only that", "Reuse needs a new grant"] },
    { title: "Visible consent", icon: SvgIcons.Info, items: ["【User-facing】 prompt per grant", "A live indicator for sensors", "One-tap revoke in the host"] },
]

const OPEN_CELLS: Array<TextGridCell> = [
    { title: "Engine choice", icon: SvgIcons.Clock, items: ["Interpreted vs JIT vs native", "Bytecode verification cost", "Who audits the compiler"] },
    { title: "Applet-to-applet", icon: SvgIcons.Menu, items: ["Do applets 【talk to each other】?", "Mediated by the host, or not", "Composing two on screen"] },
    { title: "Offline & lifecycle", icon: SvgIcons.Spinner, items: ["Suspended vs 【killed】, when?", "What the applet 【sees】: suspend/kill events?", "Prewarmed pool size; 【min host version】", "Update story for cached apps"] },
    { title: "Surface area", icon: SvgIcons.Settings, items: ["How much UI may an applet draw?", "Do we allow custom renderers?", "A11y and IME through the host"] },
    { title: "Diagnostics", icon: SvgIcons.Info, items: ["What may the host 【report】 about an applet?", "Crash dumps carry 【PII】 — minimize first", "Telemetry is a 【capability】, not a default", "A 【debug protocol】 for agent-driven dev"] },
]

const ENVELOPE: string = `interface Message {
    magic:      int         // framing sentinel
    version:    int         // protocol version
    kind:       Kind        // event | call | reply | error
    channel:    Channel     // input | render | rpc
    capability: int         // 0 = no capability
    payload:    Uint8Array  // DirectBuffer
}`
// ── Cover & close ───────────────────────────────────────────────────────────

@memo
function Cover(): void {
    CoverSlide("Mini Apps on OpenHarmony", "Safe, sandboxed sub-apps behind a stable wire protocol", "system design")
}

@memo
function Close(): void {
    CoverSlide("The guest you can fully control and watch", "Hardened processes, pure actors, a stable wire — trust through control, not assumption.", "mini apps · system design")
}

// ── The model ───────────────────────────────────────────────────────────────

@memo
function Overview(): void {
    DenseSlide("The model", (): void => {
        DenseBody((): void => {
            DenseColumns(
                (): void => {
                    DenseArticle("The host process", [
                        "Launcher + voice assistant are the 【trusted host】",
                        "Owns input, rendering, 【policy】; spawns & supervises every applet",
                    ])
                },
                (): void => {
                    DenseArticle("The mini-app process", [
                        "Each mini-app is a 【separate hardened process】",
                        "Lowered privileges via 【seccomp + namespaces】, reachable only via 【safe IPC】",
                    ])
                },
            )
            DenseFigure("One host, many hardened guests", (): void => {
                Diagram(HOST_MODEL_SOURCE)
            })
        })
    }, "host & sandboxes", "01")
}

// ── Why processes ───────────────────────────────────────────────────────────

@memo
function WhyProcesses(): void {
    DenseSlide("Why process isolation", (): void => {
        DenseBody((): void => {
            TextGrid(WHY_CELLS, 2)
        })
    }, "the case for sandboxes", "02")
}

// ── Actor model ─────────────────────────────────────────────────────────────

@memo
function Actors(): void {
    DenseSlide("Execution model · pure actors", (): void => {
        DenseBody((): void => {
            DenseColumns(
                (): void => {
                    DenseArticle("An actor", [
                        "A mini-app is one 【actor】: mailbox + behavior + state",
                        "Everything is a 【message】 — no shared memory",
                        "State changes only inside its own behavior",
                    ])
                },
                (): void => {
                    DenseArticle("Supervision", [
                        "The host 【supervises and restarts】 a failed actor",
                        "Failure is a 【message】, not an exception",
                        "Backpressure pauses a hot actor's mailbox",
                    ])
                },
            )
            DenseFigure("A message, end to end", (): void => {
                Diagram(ACTOR_SOURCE)
            })
        })
    }, "no shared memory", "03")
}

// ── Axiom ───────────────────────────────────────────────────────────────────

@memo
function Axiom(): void {
    QuoteSlide("A mini-app is a guest. The host trusts nothing it does.", "design axiom")
}

// ── Sandbox ─────────────────────────────────────────────────────────────────

@memo
function Sandbox(): void {
    DenseSlide("The sandbox", (): void => {
        DenseBody((): void => {
            DenseFigure("Layered hardening", (): void => {
                Diagram(SANDBOX_SOURCE)
            })
            DenseColumns(
                (): void => {
                    DenseArticle("Lowered privileges", [
                        "Start from 【no ambient authority】",
                        "Grant only 【declared】 rights; drop to a restricted uid",
                    ])
                },
                (): void => {
                    DenseArticle("The filter", [
                        "A 【syscall filter】 blocks what is unneeded",
                        "【Namespaces】 give a private view; the host mediates outbound",
                    ])
                },
            )
        })
    }, "defense in depth", "04")
}

// ── Footprint ───────────────────────────────────────────────────────────────

@memo
function Footprint(): void {
    TableSlide("Controlled footprint",
        ["Resource", "Budget", "Enforcement"],
        [
            ["Memory", "64 MB / applet", "OOM-killed beyond"],
            ["CPU", "10% of a core", "cgroup quota"],
            ["Battery", "no wakelocks, no polling", "host suspends an idle applet"],
            ["Screen space", "granted region only", "host composites every draw op"],
            ["User attention", "throttled prompts & toasts", "host queues what the user sees"],
            ["Sensors", "session-scoped, one at a time", "host gates camera / mic / location"],
            ["LLM tokens", "per-turn budget", "host meters spend"],
            ["Network", "host-mediated", "pushes via host"],
            ["Storage", "quota per applet", "scoped dir"],
        ], "every scarce resource is budgeted", "05")
}

// ── Entry & discovery ────────────────────────────────────────────────────────

@memo
function EntryDiscovery(): void {
    DenseSlide("Entry & discovery", (): void => {
        DenseBody((): void => {
            DenseColumns(
                (): void => {
                    DenseArticle("Entry points", [
                        "【Voice】 — the assistant is the host; it routes by intent",
                        "【Deep links · QR · share】 — the host owns the scheme, parses, dispatches",
                        "An applet 【never self-starts】 — no background launch",
                    ])
                },
                (): void => {
                    DenseArticle("Result routing", [
                        "A reply routes back to its 【invoker】 — voice reads, screen renders",
                        "One applet's output can be another's 【input, via the host】",
                        "【One instance】 per applet, like the app model — relaunch focuses it",
                    ])
                },
            )
            DenseFigure("From scan or sentence to applet", (): void => {
                // DiagramFigure: no wrapping, fit to the region — see the
                // lifecycle figure for the same treatment. The reveal walks
                // the three entry lanes in before the host resolves them.
                DiagramFigure(ENTRY_SOURCE, undefined, undefined, {
                    duration: 280,
                    stagger: 120,
                    edgeStagger: 90,
                })
            })
            DenseColumns(
                (): void => {
                    DenseArticle("Discovery by QR", [
                        "【Scan a tag】 at a place — the applet is just there",
                        "No store detour — 【zero-install】 first run",
                        "The tag carries a 【signed reference】, never code",
                    ])
                },
                (): void => {
                    DenseArticle("Discovery by location", [
                        "【Enter a restaurant】 — its menu applet is offered, nothing installed",
                        "The 【host】 matches precisely; the applet never sees coordinates",
                        "【Opt-in】 to surface; leaving fades the offer, silently",
                    ])
                },
            )
        })
    }, "routed by the host", "06")
}

// ── Stable wire ─────────────────────────────────────────────────────────────

@memo
function Wire(): void {
    const theme = currentSlideTheme()
    DenseSlide("Stable wire protocol", (): void => {
        DenseBody((): void => {
            DenseArticle("The guarantees", [
                "One 【versioned, length-prefixed】 envelope, 【sequence】-numbered",
                "Every message is 【capability-tagged】; unknown kinds are 【skipped】",
                "The channel is 【private by construction】 — namespaced, no shared handles",
            ])
            DenseColumns(
                (): void => {
                    DenseArticle("Payload & serialization", [
                        "Payload is a 【DirectBuffer】 — zero-copy, no JSON",
                        "A 【binary, schema-driven】 layout: fixed header, typed body",
                        "【Length-prefixed】, so a reader skips what it can't parse",
                    ])
                },
                (): void => {
                    DenseArticle("IDL to control interfaces", [
                        "An 【IDL】 generates the envelope + bindings — one source of truth",
                        "Drift is caught at 【compile time】, not on the wire",
                        "But it 【freezes】 the surface; versioning must be planned",
                    ])
                },
            )
            CodeWithNotes(ENVELOPE, "ts", "What the payload is", [
                "The 【whole message body】 — event, call, reply, render op",
                "【Zero-copy】: sender owns the DirectBuffer; reader views in place",
                "No JSON — bytes move 【by reference, as-is】",
                "Layout is fixed by 【kind + capability】; decode declared shapes only",
                "【Length-prefixed】: unknown kinds skipped, never deserialized",
            ])
        })
    }, "the envelope", "08")
}

// ── Two lanes ───────────────────────────────────────────────────────────────

@memo
function Lanes(): void {
    const theme = currentSlideTheme()
    DenseSlide("Two lanes on the wire", (): void => {
        DenseBody((): void => {
            DenseSection("Data plane", (): void => {
                DenseFlow(
                    ["input events", "mini-app", "render events"],
                    [SvgIcons.Phone, SvgIcons.Person, SvgIcons.Mirror],
                    theme.accentAlt,
                )
            })
            DenseSection("Control plane", (): void => {
                DenseFlow(
                    ["rpc call", "mini-app", "rpc reply"],
                    [SvgIcons.ArrowRight, SvgIcons.Person, SvgIcons.Check],
                    theme.accent,
                )
            })
            DenseColumns(
                (): void => {
                    DenseArticle("Data plane", [
                        "Input & render, 【high rate, loss-tolerant】",
                        "No round-trips — 【fire and forget】",
                        "Dropped frames are fine; stale is not",
                    ])
                },
                (): void => {
                    DenseArticle("Control plane", [
                        "RPC & capability calls, 【low rate, reliable】",
                        "Every call gets a 【reply or error】",
                        "Push notifications arrive 【via the host】 — the applet holds no push channel",
                        "Ordering and retries are the host's job",
                    ])
                },
            )
            DenseArticle("What reaches the applet", [
                "Pointer & touch, keys & 【IME text】, 【voice transcripts】 — host-recognized",
                "【Share payloads】 and caller-passed results — screened, capability-tagged",
                "【Nothing else**: no ambient state, no other applet's data, no raw sensors",
            ])
        })
    }, "control vs data", "09")
}

// ── Engines ─────────────────────────────────────────────────────────────────

@memo
function Engines(): void {
    DenseSlide("Execution engine", (): void => {
        DenseBody((): void => {
            Container({ widthPolicy: SizePolicy.Stretched, height: 132 }) {
                TextGrid(ENGINE_CELLS, 3)
            }
            DenseColumns(
                (): void => {
                    DenseArticle("Security posture", [
                        "The 【TCB】 shrinks with the engine — DEAL is smallest",
                        "DEAL evaluator: 【no codegen, no JIT, no cache】",
                        "Native sandbox trusts only the 【syscall filter】",
                    ])
                },
                (): void => {
                    DenseArticle("Resource accounting", [
                        "DEAL: 【predictable RAM】 — no code cache, no JIT memory",
                        "JIT peaks in CPU and cache RAM",
                        "Every engine is 【capped by the kernel】",
                    ])
                },
            )
            DenseColumns(
                (): void => {
                    DenseArticle("Distribution format", [
                        "【.dealui source】 — the host parses, validates, renders",
                        "A manifest declares the engine: 【deal-evaluator | jit | native】",
                        "Host picks the safest engine that matches the manifest",
                    ])
                },
                (): void => {
                    DenseArticle("Concurrency", [
                        "Engines stay 【single-threaded】 — the actor is the unit",
                        "Parallelism = 【more applets】, never threads",
                        "【No locks, no races】 by construction",
                    ])
                },
            )
        })
    }, "pluggable, not enforced", "10")
}

// ── Engine runtime ──────────────────────────────────────────────────────────

@memo
function EngineInternals(): void {
    DenseSlide("Execution engine · runtime", (): void => {
        DenseBody((): void => {
            CodeWithNotes(BYTECODE_SOURCE, "deal", "The distribution manifest", [
                "Ships 【.dealui source】, not bytecode — the host parses it",
                "【DealUiSurface】 renders the root view through the @memo component registry",
                "The manifest declares which engine the applet needs",
                "DEAL evaluator is the 【default and safest】 — no JIT, no codegen",
            ])
            // Items must stay shorter than the cell width: DenseText is
            // single-line by contract, and an overflowing item collapses the
            // whole grid into one run-on line.
            TextGrid(RUNTIME_CELLS, 3)
        })
    }, "distribution · safety · concurrency · speed", "11")
}

// ── Deal language ────────────────────────────────────────────────────────────

const DEAL_VIEW_SOURCE: string = `Root {
    Text { text: "Hello, deal!" }
    Button { text: "Count \#{count}" }
}`

const DEAL_LOGIC_SOURCE: string = `state {
    count = 0
}

update Increment {
    count = count + 1
}`

@memo
function Language(): void {
    const theme = currentSlideTheme()
    DenseSlide("DEAL — the mini-app language", (): void => {
        DenseBody((): void => {
            DenseColumns(
                (): void => {
                    DenseArticle("Declarative view language", [
                        "A 【.dealui file】 is a view tree with 【state + update】 blocks",
                        "Components: 【Root, Column, Row, Card, Text, Button, Input…】",
                        "Typed expressions, template literals — easy for agents to emit",
                        "【state】 declares the data model; 【update】 handles actions",
                    ])
                },
                (): void => {
                    DenseArticle("Sandboxed by construction", [
                        "Evaluator has 【no ambient access】 — no FS, no net, no host calls",
                        "State mutations are 【declared + scoped】 — the host audits",
                        "【Deterministic】: same source + state → same render every time",
                        "No JIT, no codegen — parser + evaluator is the 【TCB】",
                    ])
                },
            )
            Container({ widthPolicy: SizePolicy.Stretched, height: 8 })
            Row({
                contentGap: theme.gap * 2,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                verticalAlignment: VerticalAlignment.Top,
            }) {
                Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, verticalAlignment: VerticalAlignment.Top }) {
                    Code(DEAL_VIEW_SOURCE, "")
                }
                Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, verticalAlignment: VerticalAlignment.Top }) {
                    Code(DEAL_LOGIC_SOURCE, "")
                }
            }
        })
    }, "declarative, sandboxed, agent-friendly", "12")
}

// ── DEAL UI rendering ────────────────────────────────────────────────────────

const DEAL_PIPELINE_SOURCE: string = `flowchart LR
    SRC[".dealui source"] --> PARSE["parser"]
    PARSE --> EVAL["evaluateProgram"]
    STATE["state Value"] --> EVAL
    EVAL --> RENDER["@memo component renderer"]
    RENDER --> UI["arktsx.ui widgets"]
    icon SRC Edit
    icon PARSE Search
    icon EVAL RunningPerson
    icon STATE Database
    icon RENDER Eye
    icon UI Mirror`

@memo
function DealUiSlide(): void {
    DenseSlide("DEAL UI rendering pipeline", (): void => {
        DenseBody((): void => {
            DenseColumns(
                (): void => {
                    DenseArticle("How it works", [
                        "【.dealui source】 → parser → typed AST",
                        "【evaluateProgram】 maps the AST against 【state】",
                        "Output: a 【RenderNode[] tree】 the host renders",
                        "The state/update blocks let the applet carry its own logic",
                    ])
                },
                (): void => {
                    DenseArticle("Why it fits the mini-app model", [
                        "The applet ships a 【.dealui file】, not a binary",
                        "The host runs the 【deterministic evaluator】 in-process",
                        "No sandbox escape — the evaluator has 【no ambient access】",
                        "State updates are 【host-mediated】, just like everything else",
                    ])
                },
            )
            DenseFigure("From source to pixels", (): void => {
                Diagram(DEAL_PIPELINE_SOURCE)
            })
        })
    }, "parser → evaluator → renderer", "13")
}

// ── API surface ─────────────────────────────────────────────────────────────

const API_TS_SOURCE: string = `const reply = host.call("storage.write", {
    key: "draft", value: body,
    capability: Capability.Storage,
})
switch (reply.kind) {
    case "ok":     render(reply.value); break
    case "denied": showRevoked(); break
}`

const API_MD_SOURCE: string = `kind: call
capability: storage.write
channel: rpc
sequence: 42
payload: { key: draft, value: <opaque> }`

@memo
function ApiSurface(): void {
    DenseSlide("API surface", (): void => {
        DenseBody((): void => {
            DenseColumns(
                (): void => {
                    DenseArticle("Generic message-passing", [
                        "A single 【sendMessage / recvMessage】 pair, opaque payloads",
                        "Simple and stable, but hard to evolve",
                    ])
                },
                (): void => {
                    DenseArticle("Typed capability surface", [
                        "A 【declared capability】 per call, validated by the host",
                        "Discoverable — more surface to lock down",
                    ])
                },
            )
            CodeColumns(API_TS_SOURCE, "ts", API_MD_SOURCE, "md")
            DenseArticle("Recommendation", [
                "【Capability-gated】 typed calls riding one generic envelope",
                "Versioned, so old applets keep working unchanged",
                "Reject unknown kinds at the 【host, before the applet sees them】",
            ])
        })
    }, "generic vs typed", "13")
}

// ── Applet identity ─────────────────────────────────────────────────────────

@memo
function Identity(): void {
    DenseSlide("Applet identity", (): void => {
        DenseBody((): void => {
            TextGrid(IDENTITY_CELLS, 3)
            DenseFlow(["key pair", "sign package", "verify at install", "bind grants", "revoke on abuse"])
            DenseColumns(
                (): void => {
                    DenseArticle("Why identity is first", [
                        "Capabilities are 【unforgeable】 only because the signer is known",
                        "A 【repackaged or tampered】 applet fails verification",
                        "【Accountability】: a misbehaving applet names its author",
                        "Identity is the 【root of trust】, not a checkbox",
                    ])
                },
                (): void => {
                    DenseArticle("Legal & compliance", [
                        "The platform is a 【neutral host】, not the publisher",
                        "【Acceptance】 of terms is recorded and auditable",
                        "Terms and 【signing identity】 travel together — revoke one, revoke both",
                        "【Takedown】 targets a key, not a binary",
                    ])
                },
            )
        })
    }, "signed, distributed, accountable", "07")
}

// ── Capabilities ────────────────────────────────────────────────────────────

@memo
function Capabilities(): void {
    DenseSlide("Capability-gated permissions", (): void => {
        DenseBody((): void => {
            TextGrid(CAPABILITY_CELLS, 4)
            DenseColumns(
                (): void => {
                    DenseArticle("Challenges & questions", [
                        "Who 【scopes a new capability】, and who audits it?",
                        "Do we allow 【compound】 capabilities, or one per grant?",
                        "How do 【pushes】 wake a suspended applet — the host, never a raw channel?",
                        "What does a 【revoked grant】 do to an in-flight call?",
                    ])
                },
                (): void => {
                    DenseArticle("Legal & compliance", [
                        "【GDPR Art 5】: data minimization, purpose limitation",
                        "【PIPL】: separate consent per purpose, right to erasure",
                        "【Auditable】 grants — every capability use is logged",
                        "Grants must be 【portable and revocable】 by the user",
                    ])
                },
            )
        })
    }, "explicit, unforgeable", "14")
}

// ── PII / data minimization ─────────────────────────────────────────────────

@memo
function DataMinimization(): void {
    DenseSlide("User data minimization", (): void => {
        DenseBody((): void => {
            TextGrid(PII_CELLS, 2)
            DenseColumns(
                (): void => {
                    DenseArticle("Challenges & questions", [
                        "How 【coarse】 is coarse enough — city vs 1 km?",
                        "【Re-identification】 risk: can fuzzed data be joined?",
                        "When is a 【hashed ID】 still a personal identifier?",
                        "Who guarantees 【deletion】 once a grant ends?",
                    ])
                },
                (): void => {
                    DenseArticle("Legal & compliance", [
                        "【GDPR Art 25】: data protection by design & default",
                        "【PIPL】: minimize collection, notify, allow erasure",
                        "【Retention limits】 — data dies with its purpose",
                        "【Cross-border】: keep identifiers out of transit",
                    ])
                },
            )
        })
    }, "the applet sees the least identifying view", "15")
}

// ── Permission lifecycle ────────────────────────────────────────────────────

// The request/result shape of a runtime permission call. A discriminated union
// result (granted | denied | ask-again) means a denial never blocks the actor;
// the active grant set and revocation are host-side, detailed beside this block.
const REQUEST_SOURCE: string = `const r = await host.request("camera", { purpose: "scan" })
if (r.kind == "granted") { capture() }
else if (r.kind == "denied") { showRationale() }`

const LIFECYCLE_SOURCE: string = `flowchart LR
    Declare["declare"] --> Request["request"]
    Request --> Grant["grant"]
    Grant --> Use["use"]
    Use --> Audit["audit"]
    Audit --> Revoke["revoke"]
    icon Declare Paste
    icon Request Bell
    icon Grant Check
    icon Use RunningPerson
    icon Audit Search
    icon Revoke Delete`

// The same six-stage chain as LIFECYCLE_SOURCE, split into three cumulative
// scenes for the fragment-stepped build: static declaration → the runtime
// request/grant/use loop → the audit and revoke that close it. Shared node
// ids keep the chain anchored while the later stages extend it.
const LIFECYCLE_SCENES: string[] = [
    `flowchart LR
    Declare["declare"] --> Request["request"]
    icon Declare Paste
    icon Request Bell`,
    `flowchart LR
    Declare["declare"] --> Request["request"]
    Request --> Grant["grant"]
    Grant --> Use["use"]
    icon Declare Paste
    icon Request Bell
    icon Grant Check
    icon Use RunningPerson`,
    LIFECYCLE_SOURCE,
]

@memo
function Lifecycle(): void {
    DenseSlide("Permission lifecycle", (): void => {
        DenseBody((): void => {
            DenseFigure("The path", (): void => {
                // DiagramScenesFigure, not Diagram: figures zoom rather than
                // wrap, so the six permission stages stay one straight line,
                // and the deck's Next button extends the chain scene by scene
                // (see fragmentCount on the lifecycle slideOf). Zoom stays at
                // 1 — the chain is width-limited, so anything above 1 pushes
                // the ends past the region and clips them.
                Container({ widthPolicy: SizePolicy.Stretched, height: 170 }) {
                    DiagramScenesFigure(LIFECYCLE_SCENES)
                }
            })
            DenseColumns(
                (): void => {
                    DenseArticle("Kinds & examples", [
                        "【Normal】 install-time — network, vibrate",
                        "【Dangerous】 runtime — camera, location, contacts",
                        "【Special】 host-only — manage-other-applets",
                    ])
                },
                (): void => {
                    DenseArticle("Request & result", [
                        "request(perm, purpose) → 【granted | denied | ask-again】",
                        "Denied calls 【fail fast】; the actor never blocks",
                        "Results 【cached per session】 — no repeat prompt",
                    ])
                },
            )
            Code(REQUEST_SOURCE, "ts")
            DenseArticle("Grant · audit · revoke", [
                "host.granted() → the 【active grant set】 — e.g. 【camera, location】",
                "Grants are 【purpose-scoped】; they 【expire】 on pause or revoke",
                "Every use is 【logged, tamper-evident】 — audit trail",
                "Revoke is 【immediate】 & 【cascades】; in-flight use fails",
            ])
        })
    }, "declare → revoke", "16")
}

// ── Persistent state ─────────────────────────────────────────────────────────

const PERSIST_SOURCE: string = `flowchart LR
    Run["applet runs"] --> Serialize["serialize state"]
    Serialize --> Store["scoped storage"]
    Store --> Restore["restore on launch"]
    Restore --> Run
    Run --> Snapshot["engine prewarm pool"]
    icon Run RunningPerson
    icon Serialize Copy
    icon Store Save
    icon Restore Load
    icon Snapshot LightningBolt`

@memo
function PersistentState(): void {
    DenseSlide("Persistent state", (): void => {
        DenseBody((): void => {
            DenseFigure("State round-trip", (): void => {
                Diagram(PERSIST_SOURCE)
            })
            DenseColumns(
                (): void => {
                    DenseArticle("Durable vs ephemeral", [
                        "Durable: 【drafts, prefs, caches】 — versioned records",
                        "Ephemeral: 【render ops, in-flight rpc】 — never saved",
                        "Serialized on 【suspend and exit】, not every frame",
                    ])
                },
                (): void => {
                    DenseArticle("Integrity & isolation", [
                        "【Scoped】 per-applet dir — no global filesystem view",
                        "Atomic writes + 【checksums】; reset on corruption",
                        "Uninstall 【rotates keys and wipes】 the applet's store",
                        "The prewarm pool is 【engine-level】 — app state stays separate",
                    ])
                },
            )
        })
    }, "state that survives the process", "17")
}

// ── Rendering composition ───────────────────────────────────────────────────

@memo
function Composition(): void {
    DenseSlide("Rendering composition", (): void => {
        DenseBody((): void => {
            DenseFigure("From draw ops to pixels", (): void => {
                // DiagramFigure, not Diagram: figures zoom rather than wrap,
                // so the pipeline stays one straight line. Edge labels are
                // dropped from the source (the articles carry them) — they
                // widen the chain and shrink the width-limited fit for every
                // node. Zoom stays at 1: the chain is width-limited, so a
                // bigger zoom would clip the ends out of the region. The
                // reveal draws the pipeline left to right, stage by stage.
                DiagramFigure(COMPOSITION_SOURCE, undefined, undefined, {
                    duration: 260,
                    stagger: 130,
                    edgeStagger: 110,
                })
            })
            DenseColumns(
                (): void => {
                    DenseArticle("Why not pixels", [
                        "The applet emits 【draw ops】, not raw pixels",
                        "A 【serialized picture】 replays; the host composites and rasterizes",
                    ])
                },
                (): void => {
                    DenseArticle("The SkPicture analogy", [
                        "A retained, 【resolution-independent】 display list",
                        "Replays crisply at any DPI; 【small on the wire, cheap to diff】",
                    ])
                },
            )
            DenseArticle("Assets & fonts", [
                "Assets are 【bundled, signed, manifest-addressed】 — never fetched raw",
                "The applet 【names】 fonts; the host owns the cache and rasterizes",
            ])
        })
    }, "draw ops, not pixels", "18")
}

// ── Pain points ─────────────────────────────────────────────────────────────

@memo
function PainPoints(): void {
    TableSlide("Lessons from super-apps",
        ["Pain point", "Root cause", "Our answer"],
        [
            ["WeChat setData", "JSON re-serialize every update", "typed draw ops, structural diff"],
            ["CMCS cookie bleed", "applets shared one origin", "per-applet capability + origin"],
            ["Renderer bloat", "each applet a full runtime", "shared engine, sandboxed state"],
            ["Permission sprawl", "blanket grants at install", "runtime capability gating"],
            ["Hot-update escapes", "remote code pushed at runtime", "signed, versioned, sandboxed"],
            ["Bad update ships", "no rollback path", "versioned, atomic, instant rollback"],
            ["SDK bloat", "bundled third-party native code", "capability-gated, host-mediated"],
        ], "what the industry got wrong", "19")
}

// ── Open questions ──────────────────────────────────────────────────────────

@memo
function OpenQuestions(): void {
    DenseSlide("Open questions", (): void => {
        DenseBody((): void => {
            TextGrid(OPEN_CELLS, 2)
        })
    }, "decisions still to make", "20")
}

// ── Deck ────────────────────────────────────────────────────────────────────

// Notes double as the video voiceover (edge-tts narrates them for the MP4).
export const miniAppsDeck: PresoDeck = deckOf("Mini Apps on OpenHarmony", [
    slideOf("cover", "Mini Apps on OpenHarmony", Cover, 0,
        "A system design for safe, sandboxed sub-apps that live inside the shell."),
    slideOf("model", "The model", Overview, 0,
        "A trusted host — launcher and voice assistant — spawns each mini-app into its own hardened process, sandboxed with seccomp and namespaces."),
    slideOf("why", "Why process isolation", WhyProcesses, 0,
        "Four reasons to isolate: crash containment, privilege separation, resource accounting, and a single point of policy enforcement."),
    slideOf("actor", "Execution model · pure actors", Actors, 0,
        "Every mini-app is a pure actor — a mailbox, a behavior, and state, exchanging messages with no shared memory, under a supervisor that restarts failures."),
    slideOf("axiom", "The axiom", Axiom, 0,
        "The one-line design axiom: a mini-app is a guest, and the host trusts nothing it does."),
    slideOf("sandbox", "The sandbox", Sandbox, 0,
        "Defense in depth — lowered privileges, a syscall filter, namespaces, and a capability set that the host alone controls."),
    slideOf("footprint", "Controlled footprint", Footprint, 0,
        "Every scarce resource is budgeted — memory, CPU, screen space, user attention, sensors, battery, LLM tokens, network, and storage — each enforced by the host or the kernel."),
    slideOf("entry", "Entry & discovery", EntryDiscovery, 0,
        "How a mini-app is invoked — voice, deep links, QR, and share targets, all routed by the host. Discovery is natural: walk into a restaurant and its menu applet is offered — the host matches your position precisely, the applet never sees coordinates, and nothing is installed. An applet never self-starts, and each applet has one instance, like the app model: relaunch focuses the running one."),
    slideOf("identity", "Applet identity", Identity, 0,
        "Before any capability is granted, the host must know who the applet is: a per-developer signature the host verifies, a manifest-plus-signature distribution, and per-applet terms the user accepts once."),
    slideOf("wire", "Stable wire protocol", Wire, 0,
        "One versioned, length-prefixed envelope that is ordered per channel, sequence-numbered, and capability-tagged."),
    slideOf("lanes", "Two lanes on the wire", Lanes, 0,
        "A loss-tolerant data plane for input and render events, and a reliable control plane for RPC and capability calls."),
    slideOf("engines", "Execution engine", Engines, 0,
        "The engine is not enforced: interpreted, JIT, or native-plus-sandbox — each is a pluggable option with different tradeoffs. Whatever runs it, an applet ships as signed .abc bytecode or .js source in one engine-neutral package, and stays single-threaded: parallelism comes from more applets, not threads."),
    slideOf("engine-runtime", "Execution engine · runtime", EngineInternals, 0,
        "Beyond engine choice, the applet ships as a signed package of platform-neutral bytecode — verified once, ahead-of-time compiled — and runs as a single-threaded event loop with no shared memory, kept fast by a prewarmed snapshot pool and JIT hot paths."),
    slideOf("language", "DEAL — the mini-app language", Language, 0,
        "DEAL is a declarative view language for mini-apps: .dealui files carry a view tree, state declarations, and update blocks. The host parses, validates, and renders — no JIT, no codegen. The evaluator is deterministic and has no ambient access."),
    slideOf("deal-ui", "DEAL UI rendering", DealUiSlide, 0,
        "DEAL UI is the rendering pipeline: .dealui source is parsed into a typed AST, evaluated against state into a RenderNode tree, and rendered through a @memo component registry onto arktsx.ui widgets. The platform pack provides Root, Column, Row, Card, Text, Button, Input, Spinner, Modal, and Icon."),
    slideOf("api", "API surface", ApiSurface, 0,
        "Generic sendMessage and recvMessage versus a typed capability surface — the recommendation is capability-gated typed calls on one generic envelope."),
    slideOf("capabilities", "Capability-gated permissions", Capabilities, 0,
        "Six explicit, unforgeable capabilities — contacts, microphone, location, storage, telephony, and calendar — each gated at runtime."),
    slideOf("pii", "User data minimization", DataMinimization, 0,
        "The applet sees the least identifying view of the user: coarse location, hashed identities, purpose limits, and visible consent."),
    slideOf("lifecycle", "Permission lifecycle", Lifecycle, 2,
        "Permissions move through declare, request, grant, use, audit, and revoke — and a revoked grant fails the very next call."),
    slideOf("persistent-state", "Persistent state", PersistentState, 0,
        "What survives the process: durable state serializes into a scoped, checksummed store and restores on launch, while render ops and in-flight rpc stay ephemeral."),
    slideOf("composition", "Rendering composition", Composition, 0,
        "The applet emits draw ops, not pixels — a serialized, resolution-independent picture that the host replays, composites, and rasterizes."),
    slideOf("painpoints", "Lessons from super-apps", PainPoints, 0,
        "Four failures the industry already learned: setData churn, cookie bleed, renderer bloat, and permission sprawl — and how this design answers each."),
    slideOf("open", "Open questions", OpenQuestions, 0,
        "The decisions still open: engine choice, applet-to-applet, offline lifecycle, and how much UI surface an applet may draw."),
    slideOf("close", "The guest you can fully control and watch", Close, 0,
        "The thesis, restated: every mini-app is a controlled, observable guest — we can trust it not because it behaves, but because we can watch and stop it."),
], SLIDE_WIDE, { brand: "OpenHarmony · Mini Apps", label: "System Design" })

export function main(): void {
    runPresentationCli(miniAppsDeck, {
        theme: DENSE_HUAWEI_THEME,
        transition: SlideTransitionKind.Fade,
        transitionDurationMs: 450,
        graspUrl: getGraspProxyEnv() ?? "miniapps@localhost:4001",
    })
}
