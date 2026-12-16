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
import { memoize, remember, rememberAnimatedState, rememberMutableState, RunEffect, timeAnimation } from 'arkui.incremental.runtime'
import { Canvas, FontCollection, RoundedRectangle } from 'arktsx.graphics'
import { CanvasCore } from 'arktsx.ui'
import {
    DiagramModel,
    DiagramKind,
    Direction,
    EdgeKind,
    NodeShape
} from './model/diagram'
import { parseMermaid } from './mermaid/parse'
import { layoutDiagram, PositionedDiagram } from './layout/layout'
import { makeFontCollection, ParagraphTextMeasurer } from './layout/measure'
import { defaultTheme, DiagramTheme, drawDiagram } from './render/draw'
import {
    DiagramAnimationOptions,
    resolveRevealTiming,
    revealDiagram,
    revealTotalMs,
    RevealTiming,
} from './animation/interpolate'


class DiagramBuilder {
    model: DiagramModel = new DiagramModel()
    private subgraphStack: string[] = []
    private nodeIds: Set<string> = new Set<string>()
    private edgeKeys: Set<string> = new Set<string>()

    reset(): void {
        this.model = new DiagramModel()
        this.subgraphStack = []
        this.nodeIds = new Set<string>()
        this.edgeKeys = new Set<string>()
    }

    setKind(kind: DiagramKind): void {
        this.model.kind = kind
    }

    setDirection(direction: Direction): void {
        this.model.direction = direction
    }

    addNode(id: string, label: string, shape: NodeShape): void {
        if (this.nodeIds.has(id)) return
        this.nodeIds.add(id)
        this.model.nodes.push({
            id: id,
            label: label,
            shape: shape,
            subgraph: this.subgraphStack.length > 0 ? this.subgraphStack[this.subgraphStack.length - 1] : "",
            fill: 0,
            stroke: 0,
            strokeWidth: 1,
            dashed: false,
        })
    }

    addEdge(from: string, to: string, label: string, kind: EdgeKind): void {
        this.ensureNode(from)
        this.ensureNode(to)
        const key = from + "\x00" + to + "\x00" + label + "\x00" + kind.toString()
        if (this.edgeKeys.has(key)) return
        this.edgeKeys.add(key)
        this.model.edges.push({ from: from, to: to, label: label, kind: kind })
    }

    pushSubgraph(id: string, title: string): void {
        this.model.subgraphs.push({ id: id, title: title })
        this.subgraphStack.push(id)
    }

    popSubgraph(): void {
        if (this.subgraphStack.length > 0) this.subgraphStack.pop()
    }

    private ensureNode(id: string): void {
        this.addNode(id, id, NodeShape.Rectangle)
    }
}

// Scoped builder stack for the DSL. Module-level mutable state is normally
// forbidden; this is the documented exception: the memo plugin rewrites
// contextLocalValue/@memo calls to require __memo_context, so plain (eager)
// DSL helpers cannot reach a context-local value at all. The stack is pushed
// and popped synchronously around content() — it never spans an await point
// and is unreachable outside a Diagram scope.
let builderStack: DiagramBuilder[] = []

function currentBuilder(): DiagramBuilder {
    if (builderStack.length === 0) {
        throw new Error("Diagram DSL functions must be called inside Diagram { ... }")
    }
    return builderStack[builderStack.length - 1]
}

// Reveal state held across memo re-evaluations: the per-element timing
// (resolved once — restart via `replayKey`, not by mutating options), the
// animation-clock stamp of the first frame, and the layout the wave is being
// applied to (refreshed each evaluation so a model change re-windows the
// reveal onto the current element counts).
class RevealClock {
    readonly timing: RevealTiming
    startedAt: long = -1
    target: PositionedDiagram | undefined = undefined

    constructor(timing: RevealTiming) {
        this.timing = timing
    }
}

@memo
function DiagramImpl(model: DiagramModel, theme: DiagramTheme, scale: float, animation?: DiagramAnimationOptions): void {
    const fontCollection = remember((): FontCollection => makeFontCollection())
    const measurer = remember(() => new ParagraphTextMeasurer(fontCollection))
    // memoize (not remember): a theme-only change must not re-measure every label
    const positioned = memoize(() => layoutDiagram(model, measurer))
    if (animation === undefined) {
        CanvasCore({
            widthSpec: (positioned.width * scale).toInt().toString(),
            heightSpec: (positioned.height * scale).toInt().toString(),
        }, (canvas: Canvas, rect: RoundedRectangle): void => {
            try {
                drawDiagram(canvas, rect, positioned, theme, fontCollection)
            } catch (e) {
                // A JS exception escaping into the ANI draw callback turns into
                // "FATAL: ANI function failed (status: 3)" — log it instead.
                console.log(`[diagram] draw failed: ${e}`)
            }
        })
        return
    }
    // @SuppressWarnings("redundant-non-null-assertion")
    const options = animation!
    const revealClock = remember((): RevealClock => new RevealClock(resolveRevealTiming(options)))
    revealClock.target = positioned
    // Changing the replay key rewinds the clock; the value change from the
    // frozen total back to 0 re-dirties the canvas and the wave replays.
    RunEffect(options.replayKey ?? "", (_value: string): void => { revealClock.startedAt = -1 })
    // The clock is the runtime's own `timeAnimation` (never a custom
    // TimeAnimation class — the OHOS AOT compiler crashes on a framework-level
    // generic implementation). It returns the reveal elapsed time, clamped to
    // the total so the value goes constant once the wave has finished and
    // per-frame redraws stop.
    const clock = rememberAnimatedState<double>(() => timeAnimation<double>((elapsed: long): double => {
        const reveal = revealClock
        if (reveal.startedAt < 0) {
            reveal.startedAt = elapsed
            return 0.0
        }
        const elapsedSince = (elapsed - reveal.startedAt).toDouble()
        const target = reveal.target
        if (target === undefined) return elapsedSince
        // @SuppressWarnings("redundant-non-null-assertion")
        const total = revealTotalMs(target!, reveal.timing)
        if (elapsedSince >= total) return total
        return elapsedSince
    }), true)
    CanvasCore({
        widthSpec: (positioned.width * scale).toInt().toString(),
        heightSpec: (positioned.height * scale).toInt().toString(),
    }, (canvas: Canvas, rect: RoundedRectangle): void => {
        try {
            const reveal = revealDiagram(positioned, clock.value, revealClock.timing)
            drawDiagram(canvas, rect, positioned, theme, fontCollection, undefined, reveal.progress)
        } catch (e) {
            // A JS exception escaping into the ANI draw callback turns into
            // "FATAL: ANI function failed (status: 3)" — log it instead.
            console.log(`[diagram] animated draw failed: ${e}`)
        }
    })
}

// scale must be a positive multiplier; anything else falls back to 1 (natural).
function resolveScale(scale?: float): float {
    // @SuppressWarnings("redundant-non-null-assertion")
    return scale !== undefined && scale > 0 ? scale! : 1
}

/** Render a diagram from Mermaid source text, scaled, themed, optionally animated. */
@memo
export function Mermaid(source: string, theme?: DiagramTheme, scale?: float, animation?: DiagramAnimationOptions): void {
    // memoize (not remember): remember would freeze the first parse and render
    // stale content whenever `source` changes
    const model = memoize(() => parseMermaid(source))
    // @SuppressWarnings("redundant-non-null-assertion")
    DiagramImpl(model, theme !== undefined ? theme! : defaultTheme(), resolveScale(scale), animation)
}

/**
 * Root of the declarative diagram DSL. The content lambda and the DSL helpers
 * it calls (Flowchart, DiagramNode, DiagramEdge, Subgraph) are plain functions
 * so every re-execution eagerly rebuilds the whole model.
 */
@memo
export function Diagram(content: () => void, theme?: DiagramTheme, scale?: float, animation?: DiagramAnimationOptions): void {
    const builder = remember(() => new DiagramBuilder())
    builder.reset()
    builderStack.push(builder)
    try {
        content()
    } finally {
        builderStack.pop()
    }
    // @SuppressWarnings("redundant-non-null-assertion")
    DiagramImpl(builder.model, theme !== undefined ? theme! : defaultTheme(), resolveScale(scale), animation)
}

/** Declare a flowchart with the given direction; nest DiagramNode/DiagramEdge/Subgraph inside. */
export function Flowchart(direction: Direction, content: () => void): void {
    const builder = currentBuilder()
    builder.setKind(DiagramKind.Flowchart)
    builder.setDirection(direction)
    content()
}

/** Declare a diagram node. */
export function DiagramNode(id: string, label?: string, shape?: NodeShape): void {
    const builder = currentBuilder()
    // @SuppressWarnings("redundant-non-null-assertion")
    builder.addNode(id, label !== undefined ? label! : id, shape !== undefined ? shape! : NodeShape.Rectangle)
}

/** Declare a directed edge between two nodes. */
export function DiagramEdge(from: string, to: string, label?: string, kind?: EdgeKind): void {
    const builder = currentBuilder()
    // @SuppressWarnings("redundant-non-null-assertion")
    builder.addEdge(from, to, label !== undefined ? label! : "", kind !== undefined ? kind! : EdgeKind.SolidArrow)
}

/** Group a set of nodes into a named subgraph. */
export function Subgraph(id: string, title: string, content: () => void): void {
    const builder = currentBuilder()
    builder.pushSubgraph(id, title)
    content()
    builder.popSubgraph()
}
