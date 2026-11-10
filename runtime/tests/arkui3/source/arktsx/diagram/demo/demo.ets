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

import { memo } from 'arkui.incremental.runtime.annotations'
import { remember, rememberMutableState, RepeatByArray } from 'arkui.incremental.runtime'
import {
    Alignment,
    ApplicationContext,
    ApplicationOptions,
    Button,
    Color,
    Column,
    Container,
    CurrentTabSelectOnClick,
    CurrentTabSelected,
    getGraspProxyEnv,
    indents,
    Orientation,
    roundedCorners,
    Row,
    RunApplication,
    Scrollable,
    ScrollBar,
    ScrollBarDisplayMode,
    SizePolicy,
    TabController,
    TabDescriptor,
    ScrollableBasicFlowTabs,
    Text,
    rememberScrollAdapter,
} from "arktsx.ui"
import { FontStyle } from "arktsx.graphics"
import {
    AnimatedDiagram,
    Diagram,
    DiagramEdge,
    DiagramNode,
    DiagramTheme,
    Direction,
    EdgeKind,
    Flowchart,
    Mermaid,
    NodeShape,
    PannableDiagram,
    extractMermaidBlocks,
} from "arktsx.diagram"
import { Process, readFileSync } from "arktsx.io"
import { Libc } from "arktsx.libc"
import {
    CLASS_SOURCE,
    ER_SOURCE,
    FLOWCHART_SOURCE,
    GANTT_SOURCE,
    PIE_SOURCE,
    SEQUENCE_FRAMES_SOURCE,
    SEQUENCE_SOURCE,
    STATE_SOURCE,
} from "./sources"

// A dark theme to demonstrate the color control: every DiagramTheme field is
// overridable per diagram (background, node fill/stroke, edge and text colors).
const DARK_THEME: DiagramTheme = {
    background: 0xFF1E1E2E.toInt(),
    nodeFill: 0xFF313244.toInt(),
    nodeStroke: 0xFF89B4FA.toInt(),
    edgeColor: 0xFFCDD6F4.toInt(),
    textColor: 0xFFCDD6F4.toInt(),
    fontSize: 14f,
    strokeWidth: 1.5f,
}

@memo
function DiagramTabHeader(name: string): void {
    Button({
        widthPolicy: SizePolicy.Wrapped,
        height: 28,
        padding: indents(12, 0),
        corners: roundedCorners(10, 10, 0, 0),
        onClick: CurrentTabSelectOnClick(),
    }) {
        Text(name, {
            fontStyle: CurrentTabSelected() ? FontStyle.BOLD : FontStyle.NORMAL,
            color: CurrentTabSelected() ? Color.Black : Color.Gray,
        })
    }
}

@memo
function FlowchartTab(): void {
    PannableDiagram(FLOWCHART_SOURCE)
}

@memo
function SequenceTab(): void {
    PannableDiagram(SEQUENCE_SOURCE)
}

@memo
function StateTab(): void {
    PannableDiagram(STATE_SOURCE)
}

@memo
function GanttTab(): void {
    PannableDiagram(GANTT_SOURCE)
}

@memo
function SequenceFramesTab(): void {
    PannableDiagram(SEQUENCE_FRAMES_SOURCE)
}

@memo
function ClassTab(): void {
    PannableDiagram(CLASS_SOURCE)
}

@memo
function ErTab(): void {
    PannableDiagram(ER_SOURCE)
}

@memo
function PieTab(): void {
    PannableDiagram(PIE_SOURCE)
}

@memo
function ThemeTab(): void {
    PannableDiagram(FLOWCHART_SOURCE, DARK_THEME)
}

@memo
function ScaleTab(): void {
    PannableDiagram(FLOWCHART_SOURCE, undefined, 1.5f)
}

@memo
function DslTab(): void {
    Diagram(() => {
        Flowchart(Direction.LeftRight, () => {
            DiagramNode("A", "Start", NodeShape.Stadium)
            DiagramNode("B", "Process", NodeShape.Rectangle)
            DiagramNode("C", "Decision", NodeShape.Diamond)
            DiagramNode("D", "Done", NodeShape.Circle)
            DiagramEdge("A", "B")
            DiagramEdge("B", "C", "yes")
            DiagramEdge("C", "D", "loop")
        })
    })
}

@memo
function RevealTab(): void {
    const replay = rememberMutableState<int>(0)
    Column({
        widthSpec: "100%",
        heightPolicy: SizePolicy.Stretched,
        contentAlignment: Alignment.Center,
        contentGap: 8,
    }) {
        Button({
            widthPolicy: SizePolicy.Wrapped,
            height: 28,
            padding: indents(12, 0),
            onClick: () => {
                replay.value = replay.value + 1
            },
        }) {
            Text("Replay", { color: Color.Black })
        }
        Mermaid(FLOWCHART_SOURCE, undefined, undefined, {
            duration: 320,
            stagger: 110,
            edgeStagger: 90,
            replayKey: replay.value.toString(),
        })
    }
}

// One subject, three stages: shared node ids morph in place, the cache and
// CDN enter, nothing exits — the D2 "scenes share a layout" storytelling form.
const DEPLOY_SCENES: string[] = [
    "flowchart LR\n" +
        "client[Client] --> lb[Load balancer]\n" +
        "lb --> api1[API server 1]\n" +
        "lb --> api2[API server 2]\n" +
        "api1 --> db[(Database)]\n" +
        "api2 --> db",
    "flowchart LR\n" +
        "client[Client] --> lb[Load balancer]\n" +
        "lb --> api1[API server 1]\n" +
        "lb --> api2[API server 2]\n" +
        "cache[(Cache)]\n" +
        "api1 --> cache\n" +
        "api2 --> cache\n" +
        "api1 --> db[(Database)]\n" +
        "api2 --> db",
    "flowchart LR\n" +
        "client[Client] --> cdn[CDN]\n" +
        "cdn --> lb[Load balancer]\n" +
        "lb --> api1[API server 1]\n" +
        "lb --> api2[API server 2]\n" +
        "cache[(Cache)]\n" +
        "api1 --> cache\n" +
        "api2 --> cache\n" +
        "api1 --> db[(Database)]\n" +
        "api2 --> db",
]

@memo
function ScenesTab(): void {
    const step = rememberMutableState<int>(0)
    Column({
        widthSpec: "100%",
        heightPolicy: SizePolicy.Stretched,
        contentAlignment: Alignment.Center,
        contentGap: 8,
    }) {
        Row({ contentGap: 8 }) {
            Button({
                widthPolicy: SizePolicy.Wrapped,
                height: 28,
                padding: indents(12, 0),
                onClick: () => {
                    if (step.value > 0) step.value = step.value - 1
                },
            }) {
                Text("Prev", { color: Color.Black })
            }
            Text(`Scene ${step.value + 1} / ${DEPLOY_SCENES.length}`)
            Button({
                widthPolicy: SizePolicy.Wrapped,
                height: 28,
                padding: indents(12, 0),
                onClick: () => {
                    if (step.value < DEPLOY_SCENES.length - 1) step.value = step.value + 1
                },
            }) {
                Text("Next", { color: Color.Black })
            }
        }
        AnimatedDiagram(step, DEPLOY_SCENES, undefined, undefined, { duration: 600 })
    }
}

@memo
function MarkdownTab(): void {
    const path = defaultMarkdownPath()
    const markdown = remember(() => readMarkdown(path))
    const adapter = rememberScrollAdapter()
    Container({
        widthSpec: "100%",
        heightPolicy: SizePolicy.Stretched,
    }) {
        Scrollable(adapter, {
            orientation: Orientation.Vertical,
            widthSpec: "100%",
            heightSpec: "100%",
        }) {
            if (markdown.length === 0) {
                Text("No markdown found at " + path)
            } else {
                const blocks = remember(() => extractMermaidBlocks(markdown))
                if (blocks.length === 0) {
                    Text("No mermaid blocks found in " + path)
                } else {
                    RepeatByArray(blocks,
                        (block: string, index: int) => index,
                        (block: string, index: int) => {
                            Mermaid(block)
                        })
                }
            }
        }
        ScrollBar(adapter, Orientation.Vertical, {
            displayMode: ScrollBarDisplayMode.On,
        })
    }
}

function defaultMarkdownPath(): string {
    const env = Process.current().getEnv("DIAGRAM_MD_PATH")
    if (env !== undefined && env.length > 0) return env
    return "demo/sample.md"
}

function readMarkdown(path: string): string {
    try {
        return readFileSync(path).toString()
    } catch (e) {
        // unreadable or missing file renders the empty-state hint above
        console.log("[diagram-demo] failed to read " + path)
        return ""
    }
}

@memo
function DiagramDemoApp(context: ApplicationContext): void {
    Column({
        contentAlignment: Alignment.StartCenter,
        contentGap: 2,
    }) {
        const controller = remember(() => {
            const tabs: TabDescriptor[] = []
            tabs.push({ header: @memo()() => DiagramTabHeader("Flowchart"), content: FlowchartTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("Sequence"), content: SequenceTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("Frames"), content: SequenceFramesTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("State"), content: StateTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("Gantt"), content: GanttTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("Class"), content: ClassTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("ER"), content: ErTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("Pie"), content: PieTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("Theme"), content: ThemeTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("Scale"), content: ScaleTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("DSL"), content: DslTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("Reveal"), content: RevealTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("Scenes"), content: ScenesTab })
            tabs.push({ header: @memo()() => DiagramTabHeader("Markdown"), content: MarkdownTab })
            return new TabController(tabs, { swipeEnabled: false })
        })
        ScrollableBasicFlowTabs(controller)
    }
}

export function main(): void {
    Libc.initCrashHandlers()
    const options: ApplicationOptions = {
        appTitle: "ArkTS Diagram Demo",
        frameWidth: 1024,
        frameHeight: 768,
        enableDebug: true,
        headless: false,
        graspUrl: getGraspProxyEnv(),
        onDeinitApp: () => {
            console.log("[diagram-demo] deinit, exiting")
            Libc.exit(0)
        },
    }
    RunApplication(DiagramDemoApp, options)
}
