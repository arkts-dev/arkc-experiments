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

import { memo } from 'arkui.incremental.runtime.annotations'
import { memoize, remember, rememberAnimatedState, timeAnimation } from 'arkui.incremental.runtime'
import { Canvas, FontCollection, RoundedRectangle } from 'arktsx.graphics'
import { CanvasCore } from 'arktsx.ui'
import { DiagramModel, DiagramKind, Direction, EdgeKind, NodeShape } from './model/diagram'
import { defaultLayoutOptions, layoutDiagram, PositionedDiagram } from './layout/layout'
import { makeFontCollection, ParagraphTextMeasurer } from './layout/measure'
import { defaultTheme, DiagramTheme, drawDiagram, EdgeOverride, NodeRestyle } from './render/draw'

/** One box in the graph. `fill` and `stroke` are 0xAARRGGBB. */
export class GraphNode {
    readonly id: string
    readonly label: string
    readonly fill: int
    readonly stroke: int

    constructor(id: string, label: string, fill: int, stroke: int) {
        this.id = id
        this.label = label
        this.fill = fill
        this.stroke = stroke
    }
}

/** A directed link. The arrow runs `from` → `to`. */
export class GraphLink {
    readonly from: string
    readonly to: string
    /** This link's own kind, overriding the graph's `edgeKind`. */
    readonly kind: EdgeKind | undefined

    constructor(from: string, to: string, kind?: EdgeKind) {
        this.from = from
        this.to = to
        this.kind = kind
    }
}

/** Whether a kind is drawn dashed — the only distinction the wave's restyle needs. */
function isDotted(kind: EdgeKind): boolean {
    return kind === EdgeKind.DottedArrow || kind === EdgeKind.DottedLine
}

/** How the propagation wave is paced, and where it starts. */
export interface AnimatedGraphOptions {
    /**
     * Id of the node that changed. The wave starts here and travels along the
     * arrows: a link lights when the wave reaches the node it points at, and
     * anything upstream of the change — or on a branch the change never
     * reaches — is left exactly as drawn. Omit it and nothing animates.
     */
    // @SuppressWarnings("optional-interface-property")
    activateFrom?: string
    /** Delay between one level and the next, in milliseconds (default 420). */
    // @SuppressWarnings("optional-interface-property")
    stagger?: int
    /** How long a link takes to fade back to its resting colour (default 900). */
    // @SuppressWarnings("optional-interface-property")
    fadeMs?: int
    /**
     * How long a reached link and node hold at full colour before the fade
     * begins (default 700). Without a hold the colour is only ever at full
     * strength for an instant, so a reached node reads as half-tinted.
     */
    // @SuppressWarnings("optional-interface-property")
    litHoldMs?: int
    /** Pause between one wave and the next (default 900). */
    // @SuppressWarnings("optional-interface-property")
    holdMs?: int
    /** Colour a link takes when the wave reaches it (default the brand red). */
    // @SuppressWarnings("optional-interface-property")
    litColor?: int
    /**
     * Fill a node takes once the wave reaches it (default a pale brand red).
     * A node's own fill is blended toward this, and its stroke toward
     * `litColor`, so a reached node reads as marked without its label being
     * lost against the new ground.
     */
    // @SuppressWarnings("optional-interface-property")
    litFill?: int
    /** Repeat the wave for as long as the figure is on screen (default true). */
    // @SuppressWarnings("optional-interface-property")
    loop?: boolean
    /** Graph direction (default left-to-right). */
    // @SuppressWarnings("optional-interface-property")
    direction?: Direction
    /**
     * How wide the layout is allowed to get before it wraps into strips
     * (default 6). Wrapping is right for a long Mermaid chain in a narrow
     * panel, but it puts a return edge across the strip below — and in a graph
     * of interdependent artifacts that edge crosses whatever sits there. A wide
     * default keeps a build graph on one row and the routes clear of the boxes.
     */
    // @SuppressWarnings("optional-interface-property")
    targetAspect?: float
    /**
     * Gap between sibling boxes, in layout units. Worth raising for a tall
     * graph: the figure is scaled to fit its region, so a layout limited by
     * height renders at a fixed scale — widening the layout widens the drawing
     * instead of just packing it tighter.
     */
    // @SuppressWarnings("optional-interface-property")
    nodeGap?: float
    /** Gap between ranks, in layout units. */
    // @SuppressWarnings("optional-interface-property")
    rankGap?: float
    /**
     * How a link rests (default [EdgeKind.DottedArrow]). The resting graph is a
     * diagram of structure, so a solid line would read as a path already taken.
     */
    // @SuppressWarnings("optional-interface-property")
    edgeKind?: EdgeKind
    /**
     * How a link is drawn once the wave reaches it (default
     * [EdgeKind.SolidArrow]). Paired with `edgeKind`, this is the whole visual
     * grammar of the animation: a resting style and an activated one.
     */
    // @SuppressWarnings("optional-interface-property")
    litKind?: EdgeKind
}

const DEFAULT_STAGGER: int = 420
const DEFAULT_FADE: int = 900
const DEFAULT_LIT_HOLD: int = 700
const DEFAULT_HOLD: int = 900
const DEFAULT_LIT: int = 0xFFC4161D.toInt()
// A reached node is meant to read as marked from the back of a room, so its
// fill goes to a definite red rather than a blush.
const DEFAULT_LIT_FILL: int = 0xFFF6BFC2.toInt()

/** A node's distance from the changed node, by breadth-first walk along the arrows. */
function levelsFrom(graph: PositionedDiagram, from: string): Map<string, int> {
    const levels = new Map<string, int>()
    if (from.length === 0) return levels
    levels.set(from, 0)
    const queue: string[] = [from]
    let head = 0
    while (head < queue.length) {
        const id = queue[head]
        head++
        const level = levels.get(id)
        const depth = level === undefined ? 0 : level
        for (let e = 0; e < graph.edges.length; e++) {
            if (graph.edges[e].from !== id) continue
            const next = graph.edges[e].to
            // Visited nodes are never revisited, so a cycle in the graph cannot
            // send the wave round forever — the first (shortest) arrival wins.
            if (levels.get(next) !== undefined) continue
            levels.set(next, depth + 1)
            queue.push(next)
        }
    }
    return levels
}

/** The deepest level the wave reaches, which is what the cycle length is built from. */
function deepestLevel(levels: Map<string, int>): int {
    let deepest = 0
    levels.forEach((level: int): void => {
        if (level > deepest) deepest = level
    })
    return deepest
}

/**
 * How strongly an element is marked `ageMs` after the wave reached it: full
 * strength through the hold, then a linear fade to nothing.
 */
function strengthAt(ageMs: double, litHoldMs: int, fadeMs: double): double {
    const hold = Math.max(litHoldMs, 0).toDouble()
    if (ageMs <= hold) return 1.0
    return 1.0 - (ageMs - hold) / fadeMs
}

/** Linear blend of two 0xAARRGGBB colours; `t` runs 0 (base) to 1 (lit). */
function blendColor(base: int, lit: int, t: float): int {
    if (t <= 0.0f) return base
    if (t >= 1.0f) return lit
    const a = (((base >>> 24) & 0xFF) + ((((lit >>> 24) & 0xFF) - ((base >>> 24) & 0xFF)) * t.toInt())).toInt()
    // Each masked channel is in [0, 255], so the conversion to float is exact.
    const r = (((base >>> 16) & 0xFF).toFloat() * (1 - t) + ((lit >>> 16) & 0xFF).toFloat() * t).toInt()
    const g = (((base >>> 8) & 0xFF).toFloat() * (1 - t) + ((lit >>> 8) & 0xFF).toFloat() * t).toInt()
    const b = ((base & 0xFF).toFloat() * (1 - t) + (lit & 0xFF).toFloat() * t).toInt()
    return ((a & 0xFF) << 24) | ((r & 0xFF) << 16) | ((g & 0xFF) << 8) | (b & 0xFF)
}

/**
 * The colour override for every link the wave has reached, keyed by edge index.
 *
 * A link lights when the wave arrives at the node it leaves — an edge is the
 * *dependency the reached node has*, so it carries the change onward. Links
 * whose source was never reached get no entry at all: that covers everything
 * upstream of the change and every branch it cannot reach, and the absence is
 * the point of the figure rather than an omission from it.
 */
function tintFor(
    graph: PositionedDiagram,
    levels: Map<string, int>,
    elapsedMs: double,
    stagger: int,
    fadeMs: int,
    litHoldMs: int,
    baseColor: int,
    litColor: int,
    litSolid: boolean
): Map<int, EdgeOverride> {
    const tint = new Map<int, EdgeOverride>()
    const fade = Math.max(fadeMs, 1).toDouble()
    for (let i = 0; i < graph.edges.length; i++) {
        const level = levels.get(graph.edges[i].from)
        if (level === undefined) continue
        const age = elapsedMs - level.toDouble() * stagger.toDouble()
        if (age <= 0.0) continue
        const lit = strengthAt(age, litHoldMs, fade)
        if (lit <= 0.0) continue
        // Restyled as well as recoloured: at slide distance a hue shift on a
        // dashed line is nearly invisible, a dashed line standing up solid is not.
        tint.set(i, new EdgeOverride(blendColor(baseColor, litColor, lit.toFloat()), litSolid))
    }
    return tint
}

/**
 * The fill and stroke every reached node should take, on the same clock as the
 * links. Keyed by node id; nodes the change never reaches get no entry and keep
 * the colours the caller gave them.
 */
function nodeRestyleFor(
    graph: PositionedDiagram,
    levels: Map<string, int>,
    elapsedMs: double,
    stagger: int,
    fadeMs: int,
    litHoldMs: int,
    litFill: int,
    litStroke: int
): Map<string, NodeRestyle> {
    const restyle = new Map<string, NodeRestyle>()
    const fade = Math.max(fadeMs, 1).toDouble()
    for (let i = 0; i < graph.nodes.length; i++) {
        const level = levels.get(graph.nodes[i].id)
        if (level === undefined) continue
        const age = elapsedMs - level.toDouble() * stagger.toDouble()
        if (age <= 0.0) continue
        const lit = strengthAt(age, litHoldMs, fade)
        if (lit <= 0.0) continue
        const node = graph.nodes[i]
        restyle.set(node.id, new NodeRestyle(
            blendColor(node.fill, litFill, lit.toFloat()),
            blendColor(node.stroke, litStroke, lit.toFloat())))
    }
    return restyle
}

/**
 * An arbitrary directed graph that animates change through itself.
 *
 * Nodes are boxes and links are arrows, laid out by the same engine the Mermaid
 * figures use. Give it an `activateFrom` node and a wave travels out along the
 * arrows from there, lighting each link as it arrives and letting it fade back
 * — so a graph shows what a change *reaches*: the affected path colours, the
 * unaffected graph sits still in the theme colour, and nothing is hidden or
 * redrawn to say so.
 *
 * Time never enters the layout. The clock produces one number per frame, that
 * number picks a colour per link, and the draw code is handed the result — so
 * any frame is reproducible, and with `loop` off the clock settles at a
 * constant once the wave is over and the canvas stops redrawing.
 */
@memo
export function AnimatedGraph(
    nodes: GraphNode[],
    links: GraphLink[],
    theme?: DiagramTheme,
    options?: AnimatedGraphOptions
): void {
    // @SuppressWarnings("redundant-non-null-assertion")
    const resolved = theme !== undefined ? theme! : defaultTheme()
    const from = options?.activateFrom ?? ""
    const stagger = options?.stagger ?? DEFAULT_STAGGER
    const fadeMs = options?.fadeMs ?? DEFAULT_FADE
    const litHoldMs = options?.litHoldMs ?? DEFAULT_LIT_HOLD
    const holdMs = options?.holdMs ?? DEFAULT_HOLD
    const litColor = options?.litColor ?? DEFAULT_LIT
    const litFill = options?.litFill ?? DEFAULT_LIT_FILL
    const loop = options?.loop !== false
    const direction = options?.direction ?? Direction.LeftRight
    const edgeKind = options?.edgeKind ?? EdgeKind.DottedArrow
    const litKind = options?.litKind ?? EdgeKind.SolidArrow
    const targetAspect = options?.targetAspect ?? 6.0f
    const requested = options

    const fontCollection = remember((): FontCollection => makeFontCollection())
    const measurer = remember(() => new ParagraphTextMeasurer(fontCollection))
    const positioned = memoize((): PositionedDiagram => {
        const model = new DiagramModel()
        model.kind = DiagramKind.Flowchart
        model.direction = direction
        for (let i = 0; i < nodes.length; i++) {
            model.nodes.push({
                id: nodes[i].id,
                label: nodes[i].label,
                shape: NodeShape.Rounded,
                subgraph: "",
                fill: nodes[i].fill,
                stroke: nodes[i].stroke,
                strokeWidth: 2f,
                dashed: false,
            })
        }
        for (let i = 0; i < links.length; i++) {
            const kind = links[i].kind !== undefined ? links[i].kind! : edgeKind
            model.edges.push({ from: links[i].from, to: links[i].to, label: "", kind: kind })
        }
        const options = defaultLayoutOptions()
        options.fontSize = resolved.fontSize
        options.targetAspect = targetAspect
        // @SuppressWarnings("redundant-non-null-assertion")
        if (requested!.nodeGap !== undefined) options.nodeGap = requested!.nodeGap!
        // @SuppressWarnings("redundant-non-null-assertion")
        if (requested!.rankGap !== undefined) options.rankGap = requested!.rankGap!
        return layoutDiagram(model, measurer, options)
    })
    const levels = memoize((): Map<string, int> => levelsFrom(positioned, from))
    const cycle = deepestLevel(levels).toDouble() * stagger.toDouble()
        + litHoldMs.toDouble() + fadeMs.toDouble() + holdMs.toDouble()

    const clock = rememberAnimatedState<double>(() => timeAnimation<double>((elapsed: long): double => {
        const t = elapsed.toDouble()
        if (!loop) return Math.min(t, cycle)
        if (cycle <= 0.0) return 0.0
        return t - Math.floor(t / cycle) * cycle
    }), true)

    CanvasCore({
        widthSpec: "100%",
        heightSpec: "100%",
    }, (canvas: Canvas, rect: RoundedRectangle): void => {
        try {
            const tint = from.length === 0
                ? undefined
                : tintFor(positioned, levels, clock.value, stagger, fadeMs, litHoldMs, resolved.edgeColor, litColor,
                    !isDotted(litKind))
            const restyle = from.length === 0
                ? undefined
                : nodeRestyleFor(positioned, levels, clock.value, stagger, fadeMs, litHoldMs, litFill, litColor)
            drawDiagram(canvas, rect, positioned, resolved, fontCollection, undefined, undefined, tint, restyle)
        } catch (e) {
            // A JS exception escaping into the ANI draw callback turns into
            // "FATAL: ANI function failed (status: 3)" — log it instead.
            console.log(`[diagram] animated graph draw failed: ${e}`)
        }
    })
}
