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

import { Easing, EasingCurve } from 'arkui.incremental.runtime'
import { PositionedDiagram, PositionedEdge, PositionedFrame, PositionedNode, Pt } from '../layout/layout'

/**
 * Per-element appear/draw progress (1 = fully shown, 0 = fully hidden).
 * Absent entries mean 1; an entry of 0 makes the renderer skip the element,
 * so partially-built states cost no draw work for not-yet-revealed elements.
 * `edgeProgress` is keyed by the edge's index in `PositionedDiagram.edges`.
 */
export interface DiagramProgress {
    nodeProgress: Map<string, float>
    edgeProgress: Map<int, float>
}

/** A diagram plus the per-element progress table the renderer should apply. */
export interface InterpolatedDiagram {
    positioned: PositionedDiagram
    progress: DiagramProgress
}

/** Timing of a staggered self-reveal (build-up) animation. */
export interface RevealTiming {
    /** Duration of one element's appear animation, in milliseconds. */
    duration: int
    /** Delay between consecutive nodes, in milliseconds. */
    stagger: int
    /** Delay between consecutive edges once the node wave finished, in milliseconds. */
    edgeStagger: int
    /** Per-element easing applied to each element's own 0..1 window. */
    easing: EasingCurve
    /**
     * Wave by graph level instead of one element at a time: every node at the
     * same distance from the roots appears together, then the next level. Reads
     * as a change spreading through the graph rather than a diagram assembling
     * node by node.
     */
    // @SuppressWarnings("optional-interface-property")
    byLevel?: boolean
}

/**
 * Animation request for the `Mermaid`/`Diagram` components: play a staggered
 * build-up on mount (nodes pop in, then edges wipe on). Resolve timing with
 * [resolveRevealTiming]; restart the reveal by changing `replayKey`.
 */
export interface DiagramAnimationOptions {
    /** Per-element appear duration in milliseconds (default 300). */
    // @SuppressWarnings("optional-interface-property")
    duration?: int
    /** Delay between consecutive nodes in milliseconds (default 90). */
    // @SuppressWarnings("optional-interface-property")
    stagger?: int
    /** Delay between consecutive edges in milliseconds (default 60). */
    // @SuppressWarnings("optional-interface-property")
    edgeStagger?: int
    /** Per-element easing (default `Easing.EaseOut`). */
    // @SuppressWarnings("optional-interface-property")
    easing?: EasingCurve
    /** Change this value to replay the reveal from the beginning. */
    // @SuppressWarnings("optional-interface-property")
    replayKey?: string
    /** Start the reveal over once it finishes, so the figure builds itself repeatedly. */
    // @SuppressWarnings("optional-interface-property")
    loop?: boolean
    /** How long the finished figure is held before a looping reveal starts over (default 1500). */
    // @SuppressWarnings("optional-interface-property")
    holdMs?: int
    /** Wave by graph level — see [RevealTiming.byLevel]. */
    // @SuppressWarnings("optional-interface-property")
    byLevel?: boolean
}

export function resolveRevealTiming(options: DiagramAnimationOptions): RevealTiming {
    return {
        duration: options.duration ?? 300,
        stagger: options.stagger ?? 90,
        edgeStagger: options.edgeStagger ?? 60,
        easing: options.easing ?? Easing.EaseOut,
        byLevel: options.byLevel ?? false,
    }
}

export function emptyDiagramProgress(): DiagramProgress {
    return { nodeProgress: new Map<string, float>(), edgeProgress: new Map<int, float>() }
}

function lerpF(weight: float, source: float, target: float): float {
    return source + (target - source) * weight
}

function clamp01(value: double): double {
    if (value < 0.0) return 0.0
    if (value > 1.0) return 1.0
    return value
}

function lerpColor(weight: float, source: int, target: int): int {
    const sa: float = ((source >>> 24) & 0xFF).toFloat()
    const sr: float = ((source >>> 16) & 0xFF).toFloat()
    const sg: float = ((source >>> 8) & 0xFF).toFloat()
    const sb: float = (source & 0xFF).toFloat()
    const ta: float = ((target >>> 24) & 0xFF).toFloat()
    const tr: float = ((target >>> 16) & 0xFF).toFloat()
    const tg: float = ((target >>> 8) & 0xFF).toFloat()
    const tb: float = (target & 0xFF).toFloat()
    const a = lerpF(weight, sa, ta).toInt()
    const r = lerpF(weight, sr, tr).toInt()
    const g = lerpF(weight, sg, tg).toInt()
    const b = lerpF(weight, sb, tb).toInt()
    return ((a << 24) | (r << 16) | (g << 8) | b).toInt()
}

function edgeKey(edge: PositionedEdge): string {
    return edge.from + " " + edge.to + " " + edge.label + " " + edge.kind.toString()
}

function frameKey(frame: PositionedFrame): string {
    return frame.kind + " " + frame.label
}

/**
 * Point at the given fraction (0..1) of the polyline's total arc length.
 * Fraction 0 yields the first point; fractions beyond the end yield the last.
 */
export function pointAtPolylineFraction(points: Pt[], fraction: float): Pt {
    if (points.length === 0) return { x: 0f, y: 0f }
    if (points.length === 1) return { x: points[0].x, y: points[0].y }
    const clamped = fraction < 0f ? 0f : (fraction > 1f ? 1f : fraction)
    let total: float = 0f
    for (let i = 1; i < points.length; i++) {
        const dx = points[i].x - points[i - 1].x
        const dy = points[i].y - points[i - 1].y
        total += Math.sqrt(dx * dx + dy * dy).toFloat()
    }
    if (total <= 0f) return { x: points[0].x, y: points[0].y }
    let remaining = total * clamped
    for (let i = 1; i < points.length; i++) {
        const dx = points[i].x - points[i - 1].x
        const dy = points[i].y - points[i - 1].y
        const segment = Math.sqrt(dx * dx + dy * dy).toFloat()
        if (segment >= remaining || i === points.length - 1) {
            const part = segment > 0f ? remaining / segment : 0f
            return {
                x: points[i - 1].x + dx * part,
                y: points[i - 1].y + dy * part,
            }
        }
        remaining -= segment
    }
    return { x: points[points.length - 1].x, y: points[points.length - 1].y }
}

/**
 * Prefix of the polyline covering the given fraction (0..1) of its arc length.
 * The cut point is interpolated onto the segment it lands in, so a growing
 * edge ends exactly where the wipe front is.
 */
export function trimPolyline(points: Pt[], fraction: float): Pt[] {
    if (points.length < 2) return points.map((p: Pt): Pt => ({ x: p.x, y: p.y }))
    const clamped = fraction < 0f ? 0f : (fraction > 1f ? 1f : fraction)
    if (clamped >= 1f) return points
    const result: Pt[] = [{ x: points[0].x, y: points[0].y }]
    let total: float = 0f
    for (let i = 1; i < points.length; i++) {
        const dx = points[i].x - points[i - 1].x
        const dy = points[i].y - points[i - 1].y
        total += Math.sqrt(dx * dx + dy * dy).toFloat()
    }
    let remaining = total * clamped
    for (let i = 1; i < points.length; i++) {
        const dx = points[i].x - points[i - 1].x
        const dy = points[i].y - points[i - 1].y
        const segment = Math.sqrt(dx * dx + dy * dy).toFloat()
        if (remaining <= segment) {
            const part = segment > 0f ? remaining / segment : 0f
            result.push({
                x: points[i - 1].x + dx * part,
                y: points[i - 1].y + dy * part,
            })
            return result
        }
        result.push({ x: points[i].x, y: points[i].y })
        remaining -= segment
    }
    return result
}

// Both routes resampled to a common point count by arc length, then lerped
// point-wise: the route morphs open instead of snapping to the new geometry.
function resampleLerp(from: Pt[], to: Pt[], weight: float): Pt[] {
    const count = Math.min(Math.max(from.length, to.length), 48)
    if (count < 2) return to.map((p: Pt): Pt => ({ x: p.x, y: p.y }))
    const result: Pt[] = []
    for (let i = 0; i < count; i++) {
        const fraction = (i.toFloat() / (count - 1).toFloat())
        const a = pointAtPolylineFraction(from, fraction)
        const b = pointAtPolylineFraction(to, fraction)
        result.push({ x: lerpF(weight, a.x, b.x), y: lerpF(weight, a.y, b.y) })
    }
    return result
}

function cloneNode(source: PositionedNode): PositionedNode {
    return {
        id: source.id,
        centerX: source.centerX,
        centerY: source.centerY,
        width: source.width,
        height: source.height,
        shape: source.shape,
        label: source.label,
        fill: source.fill,
        stroke: source.stroke,
        strokeWidth: source.strokeWidth,
        dashed: source.dashed,
        startAngle: source.startAngle,
        sweepAngle: source.sweepAngle,
        bodyText: source.bodyText,
        titleHeight: source.titleHeight,
        icon: source.icon,
        iconSize: source.iconSize,
        iconColor: source.iconColor,
    }
}

/**
 * Morph between two laid-out diagrams of the same subject (nodes matched by
 * id, edges by from/to/label/kind). Matched elements interpolate geometry;
 * elements only in `to` pop in at their target geometry (`nodeProgress`/
 * `edgeProgress` run 0..1); elements only in `from` shrink out at their old
 * geometry (progress runs 1..0). `progress` is the caller-eased 0..1 blend.
 */
export function interpolateDiagrams(
    from: PositionedDiagram,
    to: PositionedDiagram,
    progress: double
): InterpolatedDiagram {
    const weight: float = clamp01(progress).toFloat()
    const positioned: PositionedDiagram = {
        width: lerpF(weight, from.width, to.width),
        height: lerpF(weight, from.height, to.height),
        nodes: [],
        edges: [],
    }
    const nodeProgress = new Map<string, float>()
    const edgeProgress = new Map<int, float>()

    const fromNodes = new Map<string, PositionedNode>()
    for (let i = 0; i < from.nodes.length; i++) {
        fromNodes.set(from.nodes[i].id, from.nodes[i])
    }
    for (let i = 0; i < to.nodes.length; i++) {
        const target = to.nodes[i]
        const source = fromNodes.get(target.id)
        if (source === undefined) {
            positioned.nodes.push(cloneNode(target))
            nodeProgress.set(target.id, weight)
            continue
        }
        const node = cloneNode(target)
        node.centerX = lerpF(weight, source.centerX, target.centerX)
        node.centerY = lerpF(weight, source.centerY, target.centerY)
        node.width = lerpF(weight, source.width, target.width)
        node.height = lerpF(weight, source.height, target.height)
        if (source.fill !== 0 && target.fill !== 0) {
            node.fill = lerpColor(weight, source.fill, target.fill)
        }
        if (source.stroke !== 0 && target.stroke !== 0) {
            node.stroke = lerpColor(weight, source.stroke, target.stroke)
        }
        if (source.startAngle !== undefined && target.startAngle !== undefined) {
            node.startAngle = lerpF(weight, source.startAngle!, target.startAngle!)
        }
        if (source.sweepAngle !== undefined && target.sweepAngle !== undefined) {
            node.sweepAngle = lerpF(weight, source.sweepAngle!, target.sweepAngle!)
        }
        if (source.titleHeight !== undefined && target.titleHeight !== undefined) {
            node.titleHeight = lerpF(weight, source.titleHeight!, target.titleHeight!)
        }
        positioned.nodes.push(node)
    }
    const toNodeIds = new Set<string>()
    for (let i = 0; i < to.nodes.length; i++) {
        toNodeIds.add(to.nodes[i].id)
    }
    for (let i = 0; i < from.nodes.length; i++) {
        const source = from.nodes[i]
        if (!toNodeIds.has(source.id)) {
            positioned.nodes.push(cloneNode(source))
            nodeProgress.set(source.id, 1f - weight)
        }
    }

    const fromEdges = new Map<string, PositionedEdge>()
    for (let i = 0; i < from.edges.length; i++) {
        fromEdges.set(edgeKey(from.edges[i]), from.edges[i])
    }
    for (let i = 0; i < to.edges.length; i++) {
        const target = to.edges[i]
        const source = fromEdges.get(edgeKey(target))
        if (source === undefined) {
            positioned.edges.push(target)
            edgeProgress.set(i, weight)
            continue
        }
        positioned.edges.push({
            from: target.from,
            to: target.to,
            points: resampleLerp(source.points, target.points, weight),
            label: target.label,
            kind: target.kind,
            labelX: lerpF(weight, source.labelX, target.labelX),
            labelY: lerpF(weight, source.labelY, target.labelY),
            startMark: target.startMark,
            endMark: target.endMark,
            startLabel: target.startLabel,
            endLabel: target.endLabel,
        })
    }
    const toEdgeKeys = new Set<string>()
    for (let i = 0; i < to.edges.length; i++) {
        toEdgeKeys.add(edgeKey(to.edges[i]))
    }
    for (let i = 0; i < from.edges.length; i++) {
        const source = from.edges[i]
        if (!toEdgeKeys.has(edgeKey(source))) {
            positioned.edges.push(source)
            edgeProgress.set(positioned.edges.length - 1, 1f - weight)
        }
    }

    if (from.frames !== undefined || to.frames !== undefined) {
        const frames: PositionedFrame[] = []
        const fromFrames = new Map<string, PositionedFrame>()
        if (from.frames !== undefined) {
            for (let i = 0; i < from.frames!.length; i++) {
                fromFrames.set(frameKey(from.frames![i]), from.frames![i])
            }
        }
        let targets: PositionedFrame[] = []
        if (to.frames !== undefined) targets = to.frames!
        for (let i = 0; i < targets.length; i++) {
            const target = targets[i]
            const source = fromFrames.get(frameKey(target))
            if (source === undefined) {
                frames.push(target)
                continue
            }
            frames.push({
                x: lerpF(weight, source.x, target.x),
                y: lerpF(weight, source.y, target.y),
                width: lerpF(weight, source.width, target.width),
                height: lerpF(weight, source.height, target.height),
                label: target.label,
                kind: target.kind,
            })
        }
        positioned.frames = frames
    }

    return { positioned: positioned, progress: { nodeProgress: nodeProgress, edgeProgress: edgeProgress } }
}

/**
 * Staggered build-up of a single laid-out diagram: nodes pop in one by one
 * (declaration order — for flowcharts that is author order, for sequence/
 * gantt/pie it is the natural reading order), then edges wipe on along their
 * own routes. Pure in `elapsedMs`, so any frame is reproducible.
 */
export function revealDiagram(
    target: PositionedDiagram,
    elapsedMs: double,
    timing: RevealTiming
): InterpolatedDiagram {
    const progress = emptyDiagramProgress()
    const duration = timing.duration > 0 ? timing.duration : 1
    if (timing.byLevel === true) {
        const levels = nodeLevels(target)
        for (let i = 0; i < target.nodes.length; i++) {
            const start = levelOf(levels, target.nodes[i].id).toDouble() * timing.stagger.toDouble()
            const raw = clamp01((elapsedMs - start) / duration.toDouble())
            progress.nodeProgress.set(target.nodes[i].id, timing.easing(raw).toFloat())
        }
        for (let j = 0; j < target.edges.length; j++) {
            // An edge arrives with the node it feeds, so the wave shows what a
            // change reaches, not merely what has been drawn.
            const start = levelOf(levels, target.edges[j].to).toDouble() * timing.stagger.toDouble()
            const raw = clamp01((elapsedMs - start) / duration.toDouble())
            progress.edgeProgress.set(j, timing.easing(raw).toFloat())
        }
        return { positioned: target, progress: progress }
    }
    const nodeWaveEnd: double = target.nodes.length > 0
        ? (target.nodes.length - 1).toDouble() * timing.stagger.toDouble() + duration.toDouble()
        : 0.0
    for (let i = 0; i < target.nodes.length; i++) {
        const start = i.toDouble() * timing.stagger.toDouble()
        const raw = clamp01((elapsedMs - start) / duration.toDouble())
        const eased = timing.easing(raw)
        progress.nodeProgress.set(target.nodes[i].id, eased.toFloat())
    }
    for (let j = 0; j < target.edges.length; j++) {
        const start = nodeWaveEnd + j.toDouble() * timing.edgeStagger.toDouble()
        const raw = clamp01((elapsedMs - start) / duration.toDouble())
        const eased = timing.easing(raw)
        progress.edgeProgress.set(j, eased.toFloat())
    }
    return { positioned: target, progress: progress }
}

/** Total time the reveal of `target` takes under `timing`, in milliseconds. */
/** A node's level, defaulting to the roots' level when the graph does not name it. */
function levelOf(levels: Map<string, int>, id: string): int {
    const level = levels.get(id)
    return level === undefined ? 0 : level
}

/**
 * Each node's distance from the graph's roots, by breadth-first walk.
 *
 * Breadth-first rather than longest-path on purpose: a task DAG carries a
 * refine loop (a judge that sends work back to compose), and longest-path
 * relaxation would keep inflating the levels around that cycle until it hit a
 * cap. A visited-set walk simply never follows the back-edge, so a level means
 * "how far a change has to travel to reach here".
 */
export function nodeLevels(target: PositionedDiagram): Map<string, int> {
    const levels = new Map<string, int>()
    const incoming = new Map<string, int>()
    for (let i = 0; i < target.nodes.length; i++) {
        incoming.set(target.nodes[i].id, 0)
    }
    for (let e = 0; e < target.edges.length; e++) {
        const to = target.edges[e].to
        const count = incoming.get(to)
        if (count !== undefined) incoming.set(to, count + 1)
    }
    const queue: string[] = []
    for (let i = 0; i < target.nodes.length; i++) {
        const id = target.nodes[i].id
        if (incoming.get(id) === 0) {
            levels.set(id, 0)
            queue.push(id)
        }
    }
    // A graph with no root at all (every node inside a cycle) still has to know
    // where to start: begin at the first node rather than draw nothing.
    if (queue.length === 0 && target.nodes.length > 0) {
        levels.set(target.nodes[0].id, 0)
        queue.push(target.nodes[0].id)
    }
    let head = 0
    while (head < queue.length) {
        const id = queue[head]
        head++
        const level = levelOf(levels, id)
        for (let e = 0; e < target.edges.length; e++) {
            if (target.edges[e].from !== id) continue
            const next = target.edges[e].to
            if (levels.get(next) !== undefined) continue
            levels.set(next, level + 1)
            queue.push(next)
        }
    }
    return levels
}

export function revealTotalMs(target: PositionedDiagram, timing: RevealTiming): double {
    if (timing.byLevel === true) {
        const levels = nodeLevels(target)
        let deepest = 0
        for (let i = 0; i < target.nodes.length; i++) {
            const level = levelOf(levels, target.nodes[i].id)
            if (level > deepest) deepest = level
        }
        return deepest.toDouble() * timing.stagger.toDouble() + timing.duration.toDouble()
    }
    const nodeWaveEnd: double = target.nodes.length > 0
        ? (target.nodes.length - 1).toDouble() * timing.stagger.toDouble() + timing.duration.toDouble()
        : 0.0
    if (target.edges.length === 0) return nodeWaveEnd
    return nodeWaveEnd + (target.edges.length - 1).toDouble() * timing.edgeStagger.toDouble() + timing.duration.toDouble()
}
