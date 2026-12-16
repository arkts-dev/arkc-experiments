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

import { DiagramEdgeSpec, DiagramModel, DiagramNodeSpec, Direction, EdgeKind, NodeShape } from "../model/diagram"
import { TextMeasurer, TextSize } from "./measure"
import { ICON_GAP, LayoutOptions, PositionedDiagram, PositionedEdge, PositionedFrame, PositionedNode, Pt, iconSizeFor } from "./layout"

// Rank relaxation is Bellman-Ford-shaped: without a cap, adversarial edge
// ordering drives ~nodes × edges relaxations (minutes of CPU at the parser
// caps). Ranks past the longest path are already final, and diagrams deeper
// than this cap only lose vertical spreading, not node order.
const MAX_RANK_ITERATIONS: int = 1000

// Around-routing lanes for back edges (an edge whose target lies before its
// source along the main axis): clearance from the node bounds to the first
// lane, and spacing between successive lanes when a diagram has several back
// edges.
/** Breathing room between a subgraph's box and the nodes it encloses. */
const FRAME_PAD: float = 14f
const BACK_LANE_CLEAR: float = 14f
const BACK_LANE_GAP: float = 20f

/**
 * Strip wrapping for long horizontal chains: how many ranks per row and which
 * edges hop between rows. `undefined` when the diagram should lay out as one
 * line (short chain, subgraphs present, or vertical direction).
 */
interface StripPlan {
    columns: int
    strips: int
    wrapEdges: Set<string>
}

function planStrips(
    diagram: DiagramModel,
    ranks: Map<string, int>,
    rankNodes: string[][],
    sizes: Map<string, TextSize>,
    horizontal: boolean,
    options: LayoutOptions
): StripPlan | undefined {
    if (!horizontal) return undefined
    // Subgraph frames assume their nodes sit in one region; wrapping could
    // split a frame across strips.
    if (diagram.subgraphs.length > 0) return undefined
    const rankCount = rankNodes.length
    if (rankCount < 5) return undefined
    const target = options.targetAspect !== undefined ? options.targetAspect! : 1.6f
    // Rank extent along the axis (width) and the tallest rank stack across it.
    let sumExtent: float = 0f
    let maxCross: float = 0f
    for (let r = 0; r < rankCount; r++) {
        let rankExtent: float = 0f
        let rankCross: float = 0f
        for (let j = 0; j < rankNodes[r].length; j++) {
            const size = sizes.get(rankNodes[r][j])
            if (size === undefined) continue
            if (size.width > rankExtent) rankExtent = size.width
            rankCross += size.height + options.nodeGap
        }
        sumExtent += rankExtent
        if (rankCross > maxCross) maxCross = rankCross
    }
    const avgExtent = sumExtent / rankCount.toFloat()
    if (avgExtent <= 0f || maxCross <= 0f) return undefined
    // Pick the column count whose estimated aspect lands closest to the
    // target; ranks per strip are laid out in one row, strips stack with the
    // rank gap between them.
    let bestColumns = rankCount
    let bestScore: float = Infinity.toFloat()
    for (let columns = 2; columns < rankCount; columns++) {
        const strips = Math.ceil(rankCount.toFloat() / columns.toFloat()).toInt()
        const width = columns.toFloat() * avgExtent + (columns - 1).toFloat() * options.rankGap + 2f * options.margin
        const height = strips.toFloat() * maxCross + (strips - 1).toFloat() * options.rankGap + 2f * options.margin
        const aspect = width / height
        const score = Math.abs(Math.log(aspect / target).toDouble()).toFloat()
        if (score < bestScore) {
            bestScore = score
            bestColumns = columns
        }
    }
    if (bestColumns >= rankCount) return undefined
    const strips = Math.ceil(rankCount.toFloat() / bestColumns.toFloat()).toInt()
    // Edges that hop strips get the around-the-end routing in routeEdges.
    const wrapEdges = new Set<string>()
    for (let i = 0; i < diagram.edges.length; i++) {
        const edge = diagram.edges[i]
        const fromRank = ranks.get(edge.from)
        const toRank = ranks.get(edge.to)
        if (fromRank === undefined || toRank === undefined) continue
        const fromStrip = fromRank / bestColumns
        const toStrip = toRank / bestColumns
        if (fromStrip != toStrip) wrapEdges.add(edgeKey(edge.from, edge.to))
    }
    return { columns: bestColumns, strips: strips, wrapEdges: wrapEdges }
}

// Ids of the scaffolding nodes that reserve a channel. The NUL prefix cannot
// collide with a Mermaid id, so a reserved node is always distinguishable from
// a declared one.
const CHANNEL_PREFIX: string = "\u0000ch"

// Ceiling on reserved channel nodes for one layout. A multi-rank edge claims one
// per rank it skips, so an adversarial (or merely huge) Mermaid graph could turn
// E edges into O(E x ranks) extra nodes that then all go through measurement,
// ranking and alignment. Past this, later span edges keep the plain elbow.
const MAX_CHANNEL_NODES: int = 512

/** Key for an edge in the sets that track routing per edge. */
function edgeKey(from: string, to: string): string {
    return from + "\u0000" + to
}

/** One edge that spans more than one rank, and the nodes reserved for it. */
class ChannelChain {
    readonly from: string
    readonly to: string
    readonly virtuals: string[]

    constructor(from: string, to: string, virtuals: string[]) {
        this.from = from
        this.to = to
        this.virtuals = virtuals
    }
}

/** The diagram with its reserved channels in place, and the ranks to match. */
class ChannelPlan {
    readonly diagram: DiagramModel
    readonly ranks: Map<string, int>
    readonly chains: ChannelChain[]

    constructor(diagram: DiagramModel, ranks: Map<string, int>, chains: ChannelChain[]) {
        this.diagram = diagram
        this.ranks = ranks
        this.chains = chains
    }
}

/**
 * Reserve a column for every edge that spans more than one rank, by giving it a
 * virtual node in each rank it crosses — dagre's dummy nodes. Without one, its
 * cross leg either lands on the centre line of a rank it spans (drawing through
 * that rank's boxes) or wraps the figure; both read as a stray line.
 *
 * Returns undefined when nothing spans more than one rank.
 */
function planChannels(diagram: DiagramModel, ranks: Map<string, int>, strips: StripPlan | undefined): ChannelPlan | undefined {
    const chains: ChannelChain[] = []
    const nodes: DiagramNodeSpec[] = []
    for (let i = 0; i < diagram.nodes.length; i++) nodes.push(diagram.nodes[i])
    const edges: DiagramEdgeSpec[] = []
    const replaced: Set<string> = new Set<string>()
    let counter = 0
    let reserved = 0
    for (let i = 0; i < diagram.edges.length; i++) {
        const edge = diagram.edges[i]
        const fromRank = ranks.get(edge.from)
        const toRank = ranks.get(edge.to)
        if (fromRank === undefined || toRank === undefined || toRank - fromRank < 2) continue
        // Charged against RESERVED nodes, not `nodes.length` — that array is
        // pre-seeded with every declared node, so counting it would spend the
        // whole budget on a large diagram and silently leave it with no channel
        // routing at all.
        if (reserved + (toRank - fromRank - 1) > MAX_CHANNEL_NODES) continue
        // NOT handled here: a strip-wrapped layout. Its ranks are laid out per
        // strip, so the column a chain would reserve is not the column the
        // route needs, and reserving one there makes the picture worse rather
        // than better. Strip hops keep their existing routing.
        if (strips !== undefined) continue
        const virtuals: string[] = []
        for (let r = fromRank + 1; r < toRank; r++) {
            const id = `${CHANNEL_PREFIX}${counter}`
            counter++
            virtuals.push(id)
            nodes.push({
                id: id,
                label: "",
                shape: NodeShape.Rectangle,
                subgraph: "",
                fill: 0,
                stroke: 0,
                strokeWidth: 0f,
                dashed: false,
            })
        }
        if (virtuals.length === 0) continue
        reserved += virtuals.length
        chains.push(new ChannelChain(edge.from, edge.to, virtuals))
        replaced.add(edgeKey(edge.from, edge.to))
        // The direct edge becomes the chain; only the last hop carries the
        // author's label, and the arrowhead comes from the joined route.
        let previous = edge.from
        for (let v = 0; v < virtuals.length; v++) {
            edges.push({ from: previous, to: virtuals[v], label: "", kind: edge.kind })
            previous = virtuals[v]
        }
        edges.push({ from: previous, to: edge.to, label: edge.label, kind: edge.kind })
    }
    if (chains.length === 0) return undefined
    for (let i = 0; i < diagram.edges.length; i++) {
        const edge = diagram.edges[i]
        if (replaced.has(edgeKey(edge.from, edge.to))) continue
        edges.push(edge)
    }
    const ranksWithChannels: Map<string, int> = new Map<string, int>()
    for (const key of ranks.keys()) ranksWithChannels.set(key, ranks.get(key)!)
    for (let c = 0; c < chains.length; c++) {
        const base = ranks.get(chains[c].from)!
        for (let v = 0; v < chains[c].virtuals.length; v++) {
            ranksWithChannels.set(chains[c].virtuals[v], base + 1 + v)
        }
    }
    const model = new DiagramModel()
    model.kind = diagram.kind
    model.direction = diagram.direction
    model.nodes = nodes
    model.edges = edges
    model.subgraphs = diagram.subgraphs
    return new ChannelPlan(model, ranksWithChannels, chains)
}

/**
 * Fold each reserved chain back into the single edge the author wrote. The
 * virtual nodes were only ever scaffolding for the layout, so the hops are
 * concatenated into one polyline (the shared junction point is dropped) and the
 * scaffolding never reaches the drawing. The label goes on the longest leg,
 * offset perpendicular as the elbow does.
 */
function joinChannels(edges: PositionedEdge[], chains: ChannelChain[], options: LayoutOptions): PositionedEdge[] {
    const byKey: Map<string, PositionedEdge> = new Map<string, PositionedEdge>()
    for (let i = 0; i < edges.length; i++) {
        byKey.set(edgeKey(edges[i].from, edges[i].to), edges[i])
    }
    const consumed: Set<string> = new Set<string>()
    const result: PositionedEdge[] = []
    for (let c = 0; c < chains.length; c++) {
        const chain = chains[c]
        const stops: string[] = [chain.from]
        for (let v = 0; v < chain.virtuals.length; v++) stops.push(chain.virtuals[v])
        stops.push(chain.to)
        const points: Pt[] = []
        let label = ""
        let kind: EdgeKind = EdgeKind.SolidArrow
        let complete = true
        for (let s = 0; s + 1 < stops.length; s++) {
            const key = edgeKey(stops[s], stops[s + 1])
            const leg = byKey.get(key)
            if (leg === undefined) {
                complete = false
                break
            }
            consumed.add(key)
            if (s === 0) kind = leg.kind
            if (leg.label.length > 0) label = leg.label
            for (let p = 0; p < leg.points.length; p++) {
                // The first point of every hop but the first repeats the
                // previous hop's last point.
                if (s > 0 && p === 0) continue
                points.push(leg.points[p])
            }
        }
        if (!complete || points.length < 2) continue
        let labelX = points[0].x
        let labelY = points[0].y
        let longest: float = -1f
        for (let s = 0; s + 1 < points.length; s++) {
            const dx = points[s + 1].x - points[s].x
            const dy = points[s + 1].y - points[s].y
            const length = Math.sqrt(dx * dx + dy * dy).toFloat()
            if (length <= longest) continue
            longest = length
            labelX = (points[s].x + points[s + 1].x) / 2f
            labelY = (points[s].y + points[s + 1].y) / 2f
            if (Math.abs(dx) >= Math.abs(dy)) labelY -= options.fontSize
            else labelX += options.fontSize
        }
        result.push({
            from: chain.from,
            to: chain.to,
            points: points,
            label: label,
            kind: kind,
            labelX: labelX,
            labelY: labelY,
        })
    }
    for (let i = 0; i < edges.length; i++) {
        const key = edgeKey(edges[i].from, edges[i].to)
        if (consumed.has(key)) continue
        result.push(edges[i])
    }
    return result
}

export function layoutFlowchart(diagram: DiagramModel, measurer: TextMeasurer, options: LayoutOptions): PositionedDiagram {
    const horizontal = isHorizontal(diagram.direction)
    const sizes: Map<string, TextSize> = new Map<string, TextSize>()
    for (let i = 0; i < diagram.nodes.length; i++) {
        sizes.set(diagram.nodes[i].id, measureNode(diagram.nodes[i], measurer, options))
    }
    const baseRanks = assignRanks(diagram)
    const baseMaxRank = computeMaxRank(diagram, baseRanks)
    const baseRankNodes = groupByRank(diagram, baseRanks, baseMaxRank)
    const baseRankExtent = computeExtents(baseRankNodes, sizes, horizontal)
    const strips = planStrips(diagram, baseRanks, baseRankNodes, sizes, horizontal, options)
    // Reserve a column per multi-rank edge that stays inside one strip (a strip
    // wrap already has its own hop routing).
    let working = diagram
    let ranks = baseRanks
    let rankNodes = baseRankNodes
    let rankExtent = baseRankExtent
    let chains: ChannelChain[] = []
    {
        const plan = planChannels(diagram, baseRanks, strips)
        if (plan !== undefined) {
            working = plan.diagram
            ranks = plan.ranks
            chains = plan.chains
            // Zero-size: the node reserves its slot (a node gap either side)
            // without claiming any of the axis.
            for (let i = 0; i < chains.length; i++) {
                for (let v = 0; v < chains[i].virtuals.length; v++) {
                    sizes.set(chains[i].virtuals[v], { width: 0f, height: 0f })
                }
            }
            rankNodes = groupByRank(working, ranks, computeMaxRank(working, ranks))
            rankExtent = computeExtents(rankNodes, sizes, horizontal)
        }
    }
    const centers = assignCenters(rankNodes, rankExtent, sizes, horizontal, options, strips)
    // Line the ranks up with their neighbours before the whole figure is
    // normalised onto the canvas.
    if (strips === undefined) alignRanks(centers, rankNodes, working, horizontal)
    const shifted = shiftToOrigin(centers, sizes, options)
    const routed = routeEdges(working, shifted.centers, sizes, horizontal, strips, options)
    // Fold the reserved chains back into the edges the author wrote, then
    // self-check the routes while they are still in layout coordinates.
    const routes = chains.length > 0 ? joinChannels(routed.edges, chains, options) : routed.edges
    reportRoutingAnomalies(routes, shifted.centers, sizes)

    // Back edges run on lanes past the node bounds; grow (and, for lanes that
    // stick out on the negative side, re-shift) the canvas so the detour and
    // its label stay inside the diagram.
    let width = shifted.width
    let height = shifted.height
    let shiftX = 0f
    let shiftY = 0f
    if (routed.minX < 0f) shiftX = -routed.minX
    if (routed.minY < 0f) shiftY = -routed.minY
    if (routed.maxX + options.margin > width) width = routed.maxX + options.margin
    if (routed.maxY + options.margin > height) height = routed.maxY + options.margin
    if (shiftX > 0f) width += shiftX
    if (shiftY > 0f) height += shiftY

    const nodes: PositionedNode[] = []
    for (let i = 0; i < diagram.nodes.length; i++) {
        const node = diagram.nodes[i]
        const center = shifted.centers.get(node.id)!
        const size = sizes.get(node.id)!
        nodes.push({
            id: node.id,
            centerX: center.x + shiftX,
            centerY: center.y + shiftY,
            width: size.width,
            height: size.height,
            shape: node.shape,
            label: node.label,
            fill: node.fill,
            stroke: node.stroke,
            strokeWidth: node.strokeWidth,
            dashed: node.dashed,
            subgraph: node.subgraph,
        })
        if (node.icon !== undefined) {
            nodes[nodes.length - 1].icon = node.icon
            nodes[nodes.length - 1].iconSize = iconSizeFor(options.fontSize)
            if (node.iconColor !== undefined) nodes[nodes.length - 1].iconColor = node.iconColor
        }
    }
    for (let i = 0; i < routes.length; i++) {
        const edge = routes[i]
        for (let j = 0; j < edge.points.length; j++) {
            edge.points[j].x += shiftX
            edge.points[j].y += shiftY
        }
        edge.labelX += shiftX
        edge.labelY += shiftY
    }
    resolveLabelCollisions(nodes, routes, options, measurer)
    const frames: PositionedFrame[] = []
    for (let s = 0; s < diagram.subgraphs.length; s++) {
        const group = diagram.subgraphs[s]
        let found = false
        let minX: float = 0f
        let minY: float = 0f
        let maxX: float = 0f
        let maxY: float = 0f
        for (let i = 0; i < nodes.length; i++) {
            const n = nodes[i]
            if (n.subgraph !== group.id) continue
            const left = n.centerX - n.width / 2f
            const top = n.centerY - n.height / 2f
            const right = n.centerX + n.width / 2f
            const bottom = n.centerY + n.height / 2f
            if (!found) {
                minX = left
                minY = top
                maxX = right
                maxY = bottom
                found = true
            } else {
                if (left < minX) minX = left
                if (top < minY) minY = top
                if (right > maxX) maxX = right
                if (bottom > maxY) maxY = bottom
            }
        }
        // A subgraph with no member nodes of its own draws nothing rather than
        // an empty box at the origin.
        if (!found) continue
        frames.push({
            x: minX - FRAME_PAD,
            y: minY - FRAME_PAD,
            width: (maxX - minX) + FRAME_PAD * 2f,
            height: (maxY - minY) + FRAME_PAD * 2f,
            label: group.title,
            kind: "subgraph",
        })
    }
    return { width: width, height: height, nodes: nodes, edges: routes, frames: frames }
}

// How far a label box may sit from its anchor point while being nudged.
const LABEL_NUDGE_LIMIT: float = 100f
// Gap kept between a label box and any node box / other label box.
const LABEL_CLEARANCE: float = 2f

/**
 * Post-pass label de-confliction. The router parks each label at its edge's
 * geometric midpoint, which routinely lands ON a node box or under a sibling
 * label in fan-outs. For every label (measured, not guessed): if its box
 * intersects a node box or an already-placed label, slide it along the edge's
 * own polyline — the label stays visually attached to its line — to the first
 * position that clears everything, capped at [LABEL_NUDGE_LIMIT].
 */
function resolveLabelCollisions(
    nodes: PositionedNode[],
    edges: PositionedEdge[],
    options: LayoutOptions,
    measurer: TextMeasurer
): void {
    // Node rectangles, padded by the clearance.
    const nodeRects: Rect[] = []
    for (let i = 0; i < nodes.length; i++) {
        nodeRects.push({
            left: nodes[i].centerX - nodes[i].width / 2f - LABEL_CLEARANCE,
            top: nodes[i].centerY - nodes[i].height / 2f - LABEL_CLEARANCE,
            right: nodes[i].centerX + nodes[i].width / 2f + LABEL_CLEARANCE,
            bottom: nodes[i].centerY + nodes[i].height / 2f + LABEL_CLEARANCE,
        })
    }
    // Placed labels, likewise padded.
    const placed: Array<Rect | undefined> = []
    const labelFont: float = options.fontSize * 0.75f
    for (let i = 0; i < edges.length; i++) {
        const edge = edges[i]
        if (edge.label.length === 0) {
            placed.push(undefined)
            continue
        }
        const measured = measurer.measureLine(edge.label, labelFont)
        const halfW = measured.width / 2f
        const halfH = measured.height / 2f
        let x = edge.labelX
        let y = edge.labelY
        let box: Rect = rectAt(x, y, halfW, halfH)
        if (collides(box, nodeRects, placed)) {
            // Slide along the polyline by increasing distance, both directions.
            const found = slideAlongEdge(edge, halfW, halfH, nodeRects, placed)
            if (found !== undefined) {
                x = found.x
                y = found.y
                box = rectAt(x, y, halfW, halfH)
            }
            // A label that found nowhere to go keeps its anchor: it draws on
            // its opaque pill IN FRONT of everything (third render pass), so
            // it stays readable even where it overlaps a box — burying it
            // outside the diagram bounds would crop it away entirely.
        }
        edge.labelX = x
        edge.labelY = y
        placed.push(box)
    }
}

interface Rect {
    left: float
    top: float
    right: float
    bottom: float
}

function rectAt(cx: float, cy: float, halfW: float, halfH: float): Rect {
    return { left: cx - halfW, top: cy - halfH, right: cx + halfW, bottom: cy + halfH }
}

function rectsOverlap(a: Rect, b: Rect): boolean {
    return a.left < b.right && b.left < a.right && a.top < b.bottom && b.top < a.bottom
}

function collides(box: Rect, nodeRects: Rect[], placed: Array<Rect | undefined>): boolean {
    for (let i = 0; i < nodeRects.length; i++) {
        if (rectsOverlap(box, nodeRects[i])) return true
    }
    for (let i = 0; i < placed.length; i++) {
        const p = placed[i]
        if (p !== undefined && rectsOverlap(box, p)) return true
    }
    return false
}

// Sample points along the edge polyline around the label's anchor (projected
// onto the line); return the first that clears all node boxes and placed
// labels. Candidates first keep the router's perpendicular offset; when the
// whole reachable line stays blocked (short edge in a tight rank gap), the
// search kicks the label PERPENDICULAR to its segment — into the whitespace
// between ranks — before giving up.
function slideAlongEdge(
    edge: PositionedEdge,
    halfW: float,
    halfH: float,
    nodeRects: Rect[],
    placed: Array<Rect | undefined>
): Pt | undefined {
    const total = polylineLength(edge.points)
    if (total <= 0) return undefined
    const anchor = distanceAlong(edge.points, edge.labelX, edge.labelY)
    const proj = pointWithNormal(edge.points, anchor)
    if (proj === undefined) return undefined
    const offX = edge.labelX - proj.x
    const offY = edge.labelY - proj.y
    const step: float = 12f
    for (let d = 0; d.toFloat() <= LABEL_NUDGE_LIMIT; d = (d.toFloat() + step).toInt()) {
        for (let s = -1; s <= 1; s += 2) {
            const t = anchor + (d * s).toFloat()
            if (t < 0 || t > total) continue
            const pn = pointWithNormal(edge.points, t)
            if (pn === undefined) continue
            // In-line candidate: keep the router's offset…
            const cx = pn.x + offX
            const cy = pn.y + offY
            if (!collides(rectAt(cx, cy, halfW, halfH), nodeRects, placed)) return { x: cx, y: cy }
            // …then perpendicular kicks off the segment, both sides.
            const kickBase = halfH + LABEL_CLEARANCE
            for (let k = 1; k <= 4; k++) {
                const kick = (kickBase + k.toFloat() * 10f).toFloat()
                for (let nsign = -1; nsign <= 1; nsign += 2) {
                    const kx = pn.x + pn.nx * kick * nsign.toFloat()
                    const ky = pn.y + pn.ny * kick * nsign.toFloat()
                    if (!collides(rectAt(kx, ky, halfW, halfH), nodeRects, placed)) return { x: kx, y: ky }
                }
            }
        }
    }
    return undefined
}

/** Point on the polyline at [distance], with its segment's unit normal. */
interface PtNormal {
    x: float
    y: float
    nx: float
    ny: float
}

function pointWithNormal(points: Pt[], distance: float): PtNormal | undefined {
    let remaining: float = distance
    for (let i = 1; i < points.length; i++) {
        const dx = points[i].x - points[i - 1].x
        const dy = points[i].y - points[i - 1].y
        const len = Math.sqrt(dx * dx + dy * dy).toFloat()
        if (len <= 0) continue
        if (remaining <= len) {
            const ratio = (remaining / len).toFloat()
            return {
                x: points[i - 1].x + dx * ratio,
                y: points[i - 1].y + dy * ratio,
                nx: (-dy / len),
                ny: (dx / len),
            }
        }
        remaining -= len
    }
    return undefined
}

// Distance along the polyline of the point nearest to (x, y) — where the
// label's anchor sits on its own line.
function distanceAlong(points: Pt[], x: float, y: float): float {
    let best: float = 0f
    let bestDist: float = Infinity.toFloat()
    let acc: float = 0f
    for (let i = 1; i < points.length; i++) {
        const ax = points[i - 1].x
        const ay = points[i - 1].y
        const bx = points[i].x
        const by = points[i].y
        const dx = bx - ax
        const dy = by - ay
        const lenSq = dx * dx + dy * dy
        let t: float = 0f
        if (lenSq > 0) t = ((x - ax) * dx + (y - ay) * dy) / lenSq
        if (t < 0f) t = 0f
        if (t > 1f) t = 1f
        const px = ax + dx * t
        const py = ay + dy * t
        const dist = (x - px) * (x - px) + (y - py) * (y - py)
        if (dist < bestDist) {
            bestDist = dist
            best = acc + Math.sqrt(lenSq).toFloat() * t
        }
        acc += Math.sqrt(lenSq).toFloat()
    }
    return best
}

function polylineLength(points: Pt[]): float {
    let total: float = 0f
    for (let i = 1; i < points.length; i++) {
        total += Math.sqrt((points[i].x - points[i - 1].x) * (points[i].x - points[i - 1].x) + (points[i].y - points[i - 1].y) * (points[i].y - points[i - 1].y)).toFloat()
    }
    return total
}

function isHorizontal(direction: Direction): boolean {
    return direction === Direction.LeftRight || direction === Direction.RightLeft
}

function measureNode(node: DiagramNodeSpec, measurer: TextMeasurer, options: LayoutOptions): TextSize {
    const lines = node.label.split("\n")
    let maxWidth: float = 0
    let totalHeight: float = 0
    for (let i = 0; i < lines.length; i++) {
        const size = measurer.measureLine(lines[i], options.fontSize)
        if (size.width > maxWidth) maxWidth = size.width
        totalHeight += size.height + options.lineGap
    }
    let width = maxWidth + options.nodePaddingX * 2
    let height = totalHeight + options.nodePaddingY * 2
    if (node.icon !== undefined) {
        const iconSize = iconSizeFor(options.fontSize)
        width += iconSize + ICON_GAP
        const iconHeight = iconSize + options.nodePaddingY * 2
        if (iconHeight > height) height = iconHeight
    }
    if (node.shape === NodeShape.Circle) {
        const diameter = Math.max(width, Math.max(height, 16f)).toFloat()
        return { width: diameter, height: diameter }
    }
    if (node.shape === NodeShape.Diamond) {
        return { width: width * 1.5f + 20f, height: height + 12f }
    }
    return { width: width, height: height }
}

function assignRanks(diagram: DiagramModel): Map<string, int> {
    // Detect back-edges (edges that close a cycle) with an iterative DFS; they
    // are excluded from the longest-path relaxation below. Without this, a
    // cycle makes Bellman-Ford inflate every node's rank up to the iteration
    // cap, pushing the whole cycle far from its predecessors.
    const backEdges: Set<string> = new Set<string>()
    const adjacency: Map<string, string[]> = new Map<string, string[]>()
    for (let i = 0; i < diagram.nodes.length; i++) {
        adjacency.set(diagram.nodes[i].id, [])
    }
    for (let i = 0; i < diagram.edges.length; i++) {
        const targets = adjacency.get(diagram.edges[i].from)
        if (targets !== undefined) targets.push(diagram.edges[i].to)
    }
    const visitState: Map<string, int> = new Map<string, int>()
    for (let i = 0; i < diagram.nodes.length; i++) {
        visitState.set(diagram.nodes[i].id, 0)
    }
    const iteratorIndex: Map<string, int> = new Map<string, int>()
    const stack: string[] = []
    for (let i = 0; i < diagram.nodes.length; i++) {
        const start = diagram.nodes[i].id
        if (visitState.get(start) !== 0) continue
        stack.push(start)
        visitState.set(start, 1)
        iteratorIndex.set(start, 0)
        while (stack.length > 0) {
            const node = stack[stack.length - 1]
            const neighbors = adjacency.get(node)
            const idx = iteratorIndex.get(node)
            const at = idx !== undefined ? idx : 0
            if (neighbors !== undefined && at < neighbors.length) {
                iteratorIndex.set(node, at + 1)
                const next = neighbors[at]
                const nextState = visitState.get(next)
                if (nextState === 1) {
                    backEdges.add(edgeKey(node, next))
                } else if (nextState === 0) {
                    stack.push(next)
                    visitState.set(next, 1)
                    iteratorIndex.set(next, 0)
                }
            } else {
                stack.pop()
                visitState.set(node, 2)
            }
        }
    }

    const ranks: Map<string, int> = new Map<string, int>()
    for (let i = 0; i < diagram.nodes.length; i++) {
        ranks.set(diagram.nodes[i].id, 0)
    }
    const iterationLimit = Math.min(diagram.nodes.length, MAX_RANK_ITERATIONS)
    for (let iteration = 0; iteration < iterationLimit; iteration++) {
        let changed = false
        for (let i = 0; i < diagram.edges.length; i++) {
            const edge = diagram.edges[i]
            if (backEdges.has(edgeKey(edge.from, edge.to))) continue
            const rankFrom = ranks.get(edge.from)
            const rankTo = ranks.get(edge.to)
            if (rankFrom === undefined || rankTo === undefined) continue
            if (rankTo < rankFrom + 1) {
                ranks.set(edge.to, rankFrom + 1)
                changed = true
            }
        }
        if (!changed) break
    }
    return ranks
}

function computeMaxRank(diagram: DiagramModel, ranks: Map<string, int>): int {
    let maxRank = 0
    for (let i = 0; i < diagram.nodes.length; i++) {
        const rank = ranks.get(diagram.nodes[i].id)
        if (rank !== undefined && rank > maxRank) maxRank = rank
    }
    return maxRank
}

function groupByRank(diagram: DiagramModel, ranks: Map<string, int>, maxRank: int): string[][] {
    // Outgoing degree (edges FROM a node) — the continuing path has a higher
    // degree than a dead-end branch, so ordering by it keeps the main flow on
    // the centre line and a fork's terminal branch offset to one side.
    const degree: Map<string, int> = new Map<string, int>()
    for (let i = 0; i < diagram.edges.length; i++) {
        const from = diagram.edges[i].from
        const current = degree.get(from)
        degree.set(from, (current !== undefined ? current : 0) + 1)
    }
    const rankNodes: string[][] = []
    for (let i = 0; i <= maxRank; i++) rankNodes.push([])
    for (let i = 0; i < diagram.nodes.length; i++) {
        const id = diagram.nodes[i].id
        const rank = ranks.get(id)
        if (rank !== undefined) rankNodes[rank].push(id)
    }
    // Insertion sort each rank by descending outgoing degree.
    for (let r = 0; r < rankNodes.length; r++) {
        const ids = rankNodes[r]
        for (let i = 1; i < ids.length; i++) {
            const key = ids[i]
            const keyDegree = degree.get(key)
            let j = i - 1
            while (j >= 0) {
                const prevDegree = degree.get(ids[j])
                if ((prevDegree !== undefined ? prevDegree : 0) >= (keyDegree !== undefined ? keyDegree : 0)) break
                ids[j + 1] = ids[j]
                j--
            }
            ids[j + 1] = key
        }
    }
    return rankNodes
}

function computeExtents(rankNodes: string[][], sizes: Map<string, TextSize>, horizontal: boolean): float[] {
    const extents: float[] = []
    for (let i = 0; i < rankNodes.length; i++) {
        let maxExtent: float = 0
        for (let j = 0; j < rankNodes[i].length; j++) {
            const size = sizes.get(rankNodes[i][j])
            if (size === undefined) continue
            const extent = horizontal ? size.width : size.height
            if (extent > maxExtent) maxExtent = extent
        }
        extents.push(maxExtent)
    }
    return extents
}

function medianOf(values: float[]): float {
    if (values.length === 0) return 0f
    sortAscending(values)
    return values[values.length / 2]
}

/**
 * Align the ranks to each other. [assignCenters] anchors every rank at the same
 * cross origin, so a node can end up at the far side of the figure from its
 * neighbours and every edge into it travels back across — a long line that no
 * router can remove, because it is placement, not routing.
 *
 * Sweeps both directions, shifting each rank along the cross axis by the median
 * of what its nodes ask for (the median, so one far-out neighbour cannot drag a
 * whole rank). Only the rank's offset moves, so nothing can collide that did not.
 */
function alignRanks(
    centers: Map<string, Pt>,
    rankNodes: string[][],
    diagram: DiagramModel,
    horizontal: boolean
): void {
    const predecessors: Map<string, string[]> = new Map<string, string[]>()
    const successors: Map<string, string[]> = new Map<string, string[]>()
    for (let i = 0; i < diagram.nodes.length; i++) {
        predecessors.set(diagram.nodes[i].id, [])
        successors.set(diagram.nodes[i].id, [])
    }
    for (let i = 0; i < diagram.edges.length; i++) {
        const from = diagram.edges[i].from
        const to = diagram.edges[i].to
        // Both ENDS must be known nodes, not just the key: the parser drops nodes
        // past its cap, so an edge can name a node that was never created. Every
        // other consumer of `centers` guards for that.
        if (!successors.has(to)) continue
        if (!predecessors.has(from)) continue
        successors.get(from)!.push(to)
        predecessors.get(to)!.push(from)
    }
    // Reached only through the maps above, so every id here has a centre.
    const crossOf = (id: string): float => {
        const center = centers.get(id)!
        return horizontal ? center.y : center.x
    }
    // A handful of sweeps is enough to settle: each one moves a rank at most
    // once, and the shifts shrink as the ranks line up.
    for (let sweep = 0; sweep < 4; sweep++) {
        const forward = sweep % 2 === 0
        for (let step = 0; step < rankNodes.length; step++) {
            const r = forward ? step : rankNodes.length - 1 - step
            const ids = rankNodes[r]
            if (ids.length === 0) continue
            const deltas: float[] = []
            for (let j = 0; j < ids.length; j++) {
                const id = ids[j]
                const current = crossOf(id)
                const wanted: float[] = []
                const ins = predecessors.get(id)
                if (ins !== undefined) {
                    for (let k = 0; k < ins.length; k++) wanted.push(crossOf(ins[k]))
                }
                const outs = successors.get(id)
                if (outs !== undefined) {
                    for (let k = 0; k < outs.length; k++) wanted.push(crossOf(outs[k]))
                }
                if (wanted.length === 0) continue
                deltas.push(medianOf(wanted) - current)
            }
            if (deltas.length === 0) continue
            const shift = medianOf(deltas)
            if (Math.abs(shift) < 0.5f) continue
            for (let j = 0; j < ids.length; j++) {
                const center = centers.get(ids[j])
                if (center === undefined) continue
                if (horizontal) center.y += shift
                else center.x += shift
            }
        }
    }
}

function assignCenters(
    rankNodes: string[][],
    rankExtent: float[],
    sizes: Map<string, TextSize>,
    horizontal: boolean,
    options: LayoutOptions,
    strips: StripPlan | undefined
): Map<string, Pt> {
    const centers: Map<string, Pt> = new Map<string, Pt>()
    // Without strips (or vertical), one pass down the main axis — the original
    // layout. With strips, each strip restarts the axis at the margin and the
    // strips stack along the cross axis with the rank gap between them.
    const stripCount = strips !== undefined ? strips.strips : 1
    const columns = strips !== undefined ? strips.columns : rankNodes.length
    let stripCross = options.margin
    for (let strip = 0; strip < stripCount; strip++) {
        let axis = options.margin
        let stripMaxCross: float = 0f
        const firstRank = strip * columns
        const lastRank = Math.min(firstRank + columns, rankNodes.length)
        for (let i = firstRank; i < lastRank; i++) {
            const extent = rankExtent[i]
            const ids = rankNodes[i]
            // Anchor the first (highest-degree, main-path) node on the strip's
            // centre line and stack the rest below it, instead of centring the
            // whole stack.
            let cross: float = 0
            if (ids.length > 0) {
                const firstSize = sizes.get(ids[0])!
                cross = -(horizontal ? firstSize.height : firstSize.width) / 2f
            }
            const anchor = cross
            for (let j = 0; j < ids.length; j++) {
                const size = sizes.get(ids[j])!
                const crossSize = horizontal ? size.height : size.width
                const crossCenter = stripCross + cross + crossSize / 2f
                const axisCenter = axis + extent / 2f
                if (horizontal) {
                    centers.set(ids[j], { x: axisCenter, y: crossCenter })
                } else {
                    centers.set(ids[j], { x: crossCenter, y: axisCenter })
                }
                cross += crossSize + options.nodeGap
                // Span is measured from the (negative) anchor: the first node's
                // centre sits on the strip base, so its top half counts too.
                const span = cross - options.nodeGap - anchor
                if (span > stripMaxCross) stripMaxCross = span
            }
            axis += extent + options.rankGap
        }
        // The gap between strips is the rank gap; adding it here (not at the
        // next strip's base) keeps every inter-strip distance identical.
        stripCross += stripMaxCross + options.rankGap
    }
    return centers
}

interface ShiftResult {
    centers: Map<string, Pt>
    width: float
    height: float
}

function shiftToOrigin(centers: Map<string, Pt>, sizes: Map<string, TextSize>, options: LayoutOptions): ShiftResult {
    let minX: float = Infinity.toFloat()
    let minY: float = Infinity.toFloat()
    let maxX: float = -Infinity.toFloat()
    let maxY: float = -Infinity.toFloat()
    for (const key of centers.keys()) {
        const center = centers.get(key)!
        const size = sizes.get(key)!
        const left = center.x - size.width / 2f
        const right = center.x + size.width / 2f
        const top = center.y - size.height / 2f
        const bottom = center.y + size.height / 2f
        if (left < minX) minX = left
        if (right > maxX) maxX = right
        if (top < minY) minY = top
        if (bottom > maxY) maxY = bottom
    }
    const shiftX = options.margin - minX
    const shiftY = options.margin - minY
    const shifted: Map<string, Pt> = new Map<string, Pt>()
    for (const key of centers.keys()) {
        const center = centers.get(key)!
        shifted.set(key, { x: center.x + shiftX, y: center.y + shiftY })
    }
    return {
        centers: shifted,
        width: (maxX - minX) + 2 * options.margin,
        height: (maxY - minY) + 2 * options.margin,
    }
}

interface RouteResult {
    edges: PositionedEdge[]
    // Extent of the around-routed back edges (Infinity bounds when there are
    // none), in shifted coordinates — the caller grows the canvas to fit.
    minX: float
    minY: float
    maxX: float
    maxY: float
}

// An edge whose target lies before its source along the main axis. Routed
// straight, such an edge overlaps the row's forward arrows and buries its
// arrowhead under the target box, so it takes the lane detour instead.
function isBackward(direction: Direction, from: Pt, to: Pt): boolean {
    if (direction === Direction.LeftRight) return to.x < from.x
    if (direction === Direction.RightLeft) return to.x > from.x
    if (direction === Direction.TopDown) return to.y < from.y
    return to.y > from.y
}

// Exit the source on its far side, run along a clear lane past the node
// bounds, and re-enter the target from outside — the loop-back shape a cycle
// needs to read as a cycle.
function routeBackEdge(
    edge: DiagramEdgeSpec,
    fromCenter: Pt,
    fromSize: TextSize,
    toCenter: Pt,
    toSize: TextSize,
    direction: Direction,
    lane: float,
    options: LayoutOptions
): PositionedEdge {
    // Stub from the box edge to the detour corner; short enough to stay
    // inside the canvas margin for the first lane.
    const stub = Math.min(options.rankGap * 0.3f, BACK_LANE_CLEAR).toFloat()
    let points: Pt[] = []
    let labelX: float
    let labelY: float
    if (direction === Direction.LeftRight || direction === Direction.RightLeft) {
        const sign = direction === Direction.LeftRight ? 1f : -1f
        const exitX = fromCenter.x + sign * fromSize.width / 2f
        const entryX = toCenter.x - sign * toSize.width / 2f
        points = [
            { x: exitX, y: fromCenter.y },
            { x: exitX + sign * stub, y: fromCenter.y },
            { x: exitX + sign * stub, y: lane },
            { x: entryX - sign * stub, y: lane },
            { x: entryX - sign * stub, y: toCenter.y },
            { x: entryX, y: toCenter.y },
        ]
        labelX = (exitX + entryX) / 2f
        labelY = lane
    } else {
        const sign = direction === Direction.TopDown ? 1f : -1f
        const exitY = fromCenter.y + sign * fromSize.height / 2f
        points = [
            { x: fromCenter.x, y: exitY },
            { x: fromCenter.x, y: exitY + sign * stub },
            { x: lane, y: exitY + sign * stub },
            { x: lane, y: toCenter.y },
            { x: toCenter.x - toSize.width / 2f, y: toCenter.y },
        ]
        labelX = lane
        labelY = (exitY + toCenter.y) / 2f
    }
    return { from: edge.from, to: edge.to, points: points, label: edge.label, kind: edge.kind, labelX: labelX, labelY: labelY }
}

// Clearance a routing channel keeps from the boxes it passes. Small: a dense
// graph's column gaps are narrow, and insisting on a wide channel sends the
// route out around the figure instead of down the gap it belongs in.
const CHANNEL_CLEAR: float = 4f

// Rank/column structure of a placed flowchart, in FLOW order (rank 0 is the
// source end, whatever the direction). [routeEdges] needs it to route an edge
// whose ranks are more than one apart: the plain elbow puts its cross leg at
// the midpoint of source and target, and for a two-rank span that midpoint is
// arithmetically the centre line of the rank in between — so the leg runs
// straight through that rank's nodes. Such an edge is sent through the gutters
// BETWEEN ranks instead, descending in a channel that clears every box.
//
// "main" is the axis ranks advance along (x for a horizontal diagram, y for a
// vertical one); "cross" is the other one, where columns and channels live.
class RouteGrid {
    // Rank coordinates, in flow order.
    ranks: float[] = []
    // Mid-line of the gutter between ranks[i] and ranks[i + 1].
    gutters: float[] = []
    // Distinct column coordinates, ascending.
    columns: float[] = []
    // Extent across the main axis, for a channel that has to leave the figure.
    crossMin: float = 0f
    crossMax: float = 0f
    // Every node box, for channel clearance tests.
    rects: Rect[] = []
}

// Ascending insertion sort. These arrays hold one entry per rank or column, so
// the quadratic worst case never bites, and it keeps the ordering local rather
// than depending on comparator support in Array.sort.
function sortAscending(values: float[]): void {
    for (let i = 1; i < values.length; i++) {
        const value = values[i]
        let j = i - 1
        while (j >= 0 && values[j] > value) {
            values[j + 1] = values[j]
            j--
        }
        values[j + 1] = value
    }
}

function pushDistinct(values: float[], value: float): void {
    for (let i = 0; i < values.length; i++) {
        if (Math.abs(values[i] - value) < 0.5f) return
    }
    values.push(value)
}

function rankIndexOf(grid: RouteGrid, main: float): int {
    for (let i = 0; i < grid.ranks.length; i++) {
        if (Math.abs(grid.ranks[i] - main) < 0.5f) return i
    }
    return -1
}

function buildRouteGrid(
    centers: Map<string, Pt>,
    sizes: Map<string, TextSize>,
    direction: Direction,
    horizontal: boolean
): RouteGrid {
    const grid = new RouteGrid()
    const ids: string[] = []
    for (const key of centers.keys()) ids.push(key)
    const ascending: float[] = []
    for (let i = 0; i < ids.length; i++) {
        const center = centers.get(ids[i])!
        pushDistinct(ascending, horizontal ? center.x : center.y)
    }
    sortAscending(ascending)
    // LeftRight and TopDown run along the ascending axis, the other two
    // against it — so flow order is the ascending one reversed.
    const forward = direction === Direction.LeftRight || direction === Direction.TopDown
    if (forward) {
        for (let i = 0; i < ascending.length; i++) grid.ranks.push(ascending[i])
    } else {
        for (let i = ascending.length - 1; i >= 0; i--) grid.ranks.push(ascending[i])
    }
    const farEdge: float[] = []
    const nearEdge: float[] = []
    for (let i = 0; i < grid.ranks.length; i++) {
        farEdge.push(forward ? -Infinity.toFloat() : Infinity.toFloat())
        nearEdge.push(forward ? Infinity.toFloat() : -Infinity.toFloat())
    }
    grid.crossMin = Infinity.toFloat()
    grid.crossMax = -Infinity.toFloat()
    for (let i = 0; i < ids.length; i++) {
        const center = centers.get(ids[i])!
        const size = sizes.get(ids[i])!
        const rank = rankIndexOf(grid, horizontal ? center.x : center.y)
        if (rank < 0) continue
        const halfMain = (horizontal ? size.width : size.height) / 2f
        const halfCross = (horizontal ? size.height : size.width) / 2f
        const main = horizontal ? center.x : center.y
        const cross = horizontal ? center.y : center.x
        // Far edge leads along the flow, near edge trails it.
        const far = forward ? main + halfMain : main - halfMain
        const near = forward ? main - halfMain : main + halfMain
        if (forward ? far > farEdge[rank] : far < farEdge[rank]) farEdge[rank] = far
        if (forward ? near < nearEdge[rank] : near > nearEdge[rank]) nearEdge[rank] = near
        pushDistinct(grid.columns, cross)
        grid.rects.push(rectAt(center.x, center.y, size.width / 2f, size.height / 2f))
        if (cross - halfCross < grid.crossMin) grid.crossMin = cross - halfCross
        if (cross + halfCross > grid.crossMax) grid.crossMax = cross + halfCross
    }
    sortAscending(grid.columns)
    // One gutter per adjacent rank pair: the empty lane between them.
    for (let i = 0; i + 1 < grid.ranks.length; i++) {
        grid.gutters.push((farEdge[i] + nearEdge[i + 1]) / 2f)
    }
    return grid
}

// Does the segment a→b pass through the box's interior (inset by `inset`)?
// Liang–Barsky clip: the visible portion has positive length exactly when the
// segment enters. Endpoints sitting ON a border (an edge leaving the box it
// starts at) clip to zero length and so do not count.
function segmentEntersRect(a: Pt, b: Pt, rect: Rect, inset: float): boolean {
    const left = rect.left + inset
    const right = rect.right - inset
    const top = rect.top + inset
    const bottom = rect.bottom - inset
    if (right <= left || bottom <= top) return false
    const dx = b.x - a.x
    const dy = b.y - a.y
    const p: float[] = [-dx, dx, -dy, dy]
    const q: float[] = [a.x - left, right - a.x, a.y - top, bottom - a.y]
    let t0: float = 0f
    let t1: float = 1f
    for (let i = 0; i < 4; i++) {
        if (p[i] === 0f) {
            if (q[i] < 0f) return false
            continue
        }
        const t = q[i] / p[i]
        if (p[i] < 0f) {
            if (t > t1) return false
            if (t > t0) t0 = t
        } else {
            if (t < t0) return false
            if (t < t1) t1 = t
        }
    }
    return t1 > t0
}

// Off by default: the check is O(edges × segments × nodes) with two array
// allocations per test, and its output is silent on a correct layout. Turn it on
// when a route looks wrong and you want the offending edge named rather than
// traced back from a screenshot — an edge crossing a box is indistinguishable
// from a node border in a picture.
const DEBUG_ROUTING: boolean = false

/**
 * Routing self-check: name the edge behind a segment that runs through a node
 * box. Logged rather than thrown — this walks the finished layout, and on a
 * device an exception here takes down the frame rather than the call.
 */
function reportRoutingAnomalies(
    edges: PositionedEdge[],
    centers: Map<string, Pt>,
    sizes: Map<string, TextSize>
): void {
    if (!DEBUG_ROUTING) return
    const ids: string[] = []
    const rects: Rect[] = []
    for (const key of centers.keys()) {
        const center = centers.get(key)!
        const size = sizes.get(key)!
        ids.push(key)
        rects.push(rectAt(center.x, center.y, size.width / 2f, size.height / 2f))
    }
    for (let i = 0; i < edges.length; i++) {
        const edge = edges[i]
        for (let s = 0; s + 1 < edge.points.length; s++) {
            const a = edge.points[s]
            const b = edge.points[s + 1]
            const dx = b.x - a.x
            const dy = b.y - a.y
            const length = Math.sqrt(dx * dx + dy * dy).toFloat()
            if (length < 1f) continue
            for (let r = 0; r < rects.length; r++) {
                if (!segmentEntersRect(a, b, rects[r], 1f)) continue
                // A leg that starts or ends inside its own endpoint box is the
                // edge meeting its node, not a route through a stranger.
                if (ids[r] === edge.from || ids[r] === edge.to) continue
                console.log(`[diagram] edge crosses a box: ${edge.from}->${edge.to} leg ${s} passes through node '${ids[r]}' at (${a.x.toDouble().toFixed(1)},${a.y.toDouble().toFixed(1)})-(${b.x.toDouble().toFixed(1)},${b.y.toDouble().toFixed(1)})`)
            }
        }
    }
}

function channelUsed(used: float[], value: float): boolean {
    for (let i = 0; i < used.length; i++) {
        if (Math.abs(used[i] - value) < 0.5f) return true
    }
    return false
}

// Is a channel at `cross` clear of every box between main coordinates a and b?
function channelClear(grid: RouteGrid, cross: float, a: float, b: float, horizontal: boolean): boolean {
    const lo = a < b ? a : b
    const hi = a < b ? b : a
    for (let i = 0; i < grid.rects.length; i++) {
        const rect = grid.rects[i]
        const crossLo = (horizontal ? rect.top : rect.left) - CHANNEL_CLEAR
        const crossHi = (horizontal ? rect.bottom : rect.right) + CHANNEL_CLEAR
        if (cross <= crossLo || cross >= crossHi) continue
        const mainLo = horizontal ? rect.left : rect.top
        const mainHi = horizontal ? rect.right : rect.bottom
        if (mainHi <= lo || mainLo >= hi) continue
        return false
    }
    return true
}

// An edge whose ranks are two or more apart. The plain elbow would run its
// cross leg along the centre line of a rank it spans (see [RouteGrid]), so it
// is routed in the gutters instead: out of the source into the gutter past its
// rank, across in a channel that clears every box, and into the target from the
// gutter before its rank. Returns undefined when no channel is clear, leaving
// the caller to fall back to the elbow.
function routeSpanEdge(
    edge: DiagramEdgeSpec,
    fromCenter: Pt,
    fromSize: TextSize,
    toCenter: Pt,
    toSize: TextSize,
    direction: Direction,
    horizontal: boolean,
    grid: RouteGrid,
    usedChannels: float[],
    options: LayoutOptions
): PositionedEdge | undefined {
    const fromMain = horizontal ? fromCenter.x : fromCenter.y
    const toMain = horizontal ? toCenter.x : toCenter.y
    const fromCross = horizontal ? fromCenter.y : fromCenter.x
    const toCross = horizontal ? toCenter.y : toCenter.x
    const fromRank = rankIndexOf(grid, fromMain)
    const toRank = rankIndexOf(grid, toMain)
    if (fromRank < 0 || toRank < 0 || toRank - fromRank < 2) return undefined
    if (fromRank >= grid.gutters.length || toRank - 1 >= grid.gutters.length) return undefined
    const laneIn = grid.gutters[fromRank]
    const laneOut = grid.gutters[toRank - 1]
    // Candidates: the target's own column first (a straight shot when nothing
    // occupies it), then every gap between adjacent columns, then just outside
    // the figure — a single-row diagram has no column gaps at all.
    const candidates: float[] = [toCross]
    for (let i = 0; i + 1 < grid.columns.length; i++) {
        candidates.push((grid.columns[i] + grid.columns[i + 1]) / 2f)
    }
    candidates.push(grid.crossMin - CHANNEL_CLEAR)
    candidates.push(grid.crossMax + CHANNEL_CLEAR)
    // Rank the clear ones. A channel BETWEEN the two columns keeps the route
    // compact instead of wrapping round the figure; an unused one keeps two
    // edges into the same node side by side rather than coincident; the
    // nearest to the target keeps the final approach short.
    const lo = fromCross < toCross ? fromCross : toCross
    const hi = fromCross < toCross ? toCross : fromCross
    let channel = toCross
    let bestTier = 99
    let best = Infinity.toFloat()
    for (let i = 0; i < candidates.length; i++) {
        const candidate = candidates[i]
        if (!channelClear(grid, candidate, laneIn, laneOut, horizontal)) continue
        let tier = 0
        if (candidate <= lo || candidate >= hi) tier += 2
        if (channelUsed(usedChannels, candidate)) tier += 1
        const distance = Math.abs(candidate - toCross)
        if (tier > bestTier) continue
        if (tier === bestTier && distance >= best) continue
        bestTier = tier
        best = distance
        channel = candidate
    }
    if (bestTier === 99) return undefined
    usedChannels.push(channel)
    let points: Pt[] = []
    let labelX: float
    let labelY: float
    if (horizontal) {
        const sign = direction === Direction.LeftRight ? 1f : -1f
        const exitMain = fromCenter.x + sign * fromSize.width / 2f
        const entryMain = toCenter.x - sign * toSize.width / 2f
        points = [
            { x: exitMain, y: fromCenter.y },
            { x: laneIn, y: fromCenter.y },
            { x: laneIn, y: channel },
            { x: laneOut, y: channel },
            { x: laneOut, y: toCenter.y },
            { x: entryMain, y: toCenter.y },
        ]
        // Label on the long leg — the run along the main axis at the channel —
        // offset off the line by the font size, as the elbow does.
        labelX = (laneIn + laneOut) / 2f
        labelY = channel - options.fontSize
    } else {
        const sign = direction === Direction.TopDown ? 1f : -1f
        const exitMain = fromCenter.y + sign * fromSize.height / 2f
        const entryMain = toCenter.y - sign * toSize.height / 2f
        points = [
            { x: fromCenter.x, y: exitMain },
            { x: fromCenter.x, y: laneIn },
            { x: channel, y: laneIn },
            { x: channel, y: laneOut },
            { x: toCenter.x, y: laneOut },
            { x: toCenter.x, y: entryMain },
        ]
        // The long leg here is the cross run in the gutter past the source.
        labelX = (fromCenter.x + channel) / 2f + options.fontSize
        labelY = laneIn
    }
    return { from: edge.from, to: edge.to, points: points, label: edge.label, kind: edge.kind, labelX: labelX, labelY: labelY }
}

function routeEdges(
    diagram: DiagramModel,
    centers: Map<string, Pt>,
    sizes: Map<string, TextSize>,
    horizontal: boolean,
    strips: StripPlan | undefined,
    options: LayoutOptions
): RouteResult {
    const result: PositionedEdge[] = []
    let minX: float = Infinity.toFloat()
    let minY: float = Infinity.toFloat()
    let maxX: float = -Infinity.toFloat()
    let maxY: float = -Infinity.toFloat()
    // Node bounds anchor the back-edge lanes: below the rows for horizontal
    // diagrams, beside them for vertical ones.
    let nodeMinX: float = Infinity.toFloat()
    let nodeMaxY: float = -Infinity.toFloat()
    for (const key of centers.keys()) {
        const center = centers.get(key)!
        const size = sizes.get(key)!
        const left = center.x - size.width / 2f
        const bottom = center.y + size.height / 2f
        if (left < nodeMinX) nodeMinX = left
        if (bottom > nodeMaxY) nodeMaxY = bottom
    }
    // Span routing needs the rank structure. A strip-wrapped layout has its own
    // geometry and its own hop routing, so it keeps the plain elbow.
    const grid = strips === undefined
        ? buildRouteGrid(centers, sizes, diagram.direction, horizontal)
        : undefined
    // Channels already taken by a span edge, so a second edge into the same
    // node descends beside the first instead of on top of it.
    const usedChannels: float[] = []
    let backLanes = 0
    for (let i = 0; i < diagram.edges.length; i++) {
        const edge = diagram.edges[i]
        const fromCenter = centers.get(edge.from)
        const toCenter = centers.get(edge.to)
        const fromSize = sizes.get(edge.from)
        const toSize = sizes.get(edge.to)
        if (fromCenter === undefined || toCenter === undefined || fromSize === undefined || toSize === undefined) continue
        let points: Pt[] = []
        let labelX: float
        let labelY: float
        if (strips !== undefined && strips.wrapEdges.has(edgeKey(edge.from, edge.to))) {
            // Strip hop: leave the end of one row, cross the gap between
            // strips, and enter the start of the next row from above.
            const fromBottom = fromCenter.y + fromSize.height / 2f
            const toTop = toCenter.y - toSize.height / 2f
            const midY = (fromBottom + toTop) / 2f
            points = [
                { x: fromCenter.x, y: fromBottom },
                { x: fromCenter.x, y: midY },
                { x: toCenter.x, y: midY },
                { x: toCenter.x, y: toTop },
            ]
            labelX = (fromCenter.x + toCenter.x) / 2f
            labelY = midY - options.fontSize
            result.push({ from: edge.from, to: edge.to, points: points, label: edge.label, kind: edge.kind, labelX: labelX, labelY: labelY })
            continue
        }
        if (isBackward(diagram.direction, fromCenter, toCenter)) {
            const lane = horizontal
                ? nodeMaxY + BACK_LANE_CLEAR + backLanes.toFloat() * BACK_LANE_GAP
                : nodeMinX - BACK_LANE_CLEAR - backLanes.toFloat() * BACK_LANE_GAP
            const back = routeBackEdge(edge, fromCenter, fromSize, toCenter, toSize, diagram.direction, lane, options)
            for (let j = 0; j < back.points.length; j++) {
                if (back.points[j].x < minX) minX = back.points[j].x
                if (back.points[j].x > maxX) maxX = back.points[j].x
                if (back.points[j].y < minY) minY = back.points[j].y
                if (back.points[j].y > maxY) maxY = back.points[j].y
            }
            result.push(back)
            backLanes++
            continue
        }
        // An edge spanning two or more ranks: the plain elbow below would put
        // its cross leg on the centre line of a rank it spans. Anything it
        // routes outside the node bounds grows the canvas, exactly as a
        // back-edge lane does.
        if (grid !== undefined) {
            const spanned = routeSpanEdge(edge, fromCenter, fromSize, toCenter, toSize, diagram.direction, horizontal, grid, usedChannels, options)
            if (spanned !== undefined) {
                const joined = spanned
                for (let j = 0; j < joined.points.length; j++) {
                    const point = joined.points[j]
                    if (point.x < minX) minX = point.x
                    if (point.x > maxX) maxX = point.x
                    if (point.y < minY) minY = point.y
                    if (point.y > maxY) maxY = point.y
                }
                result.push(joined)
                continue
            }
        }
        if (horizontal) {
            const fromX = diagram.direction === Direction.LeftRight ? fromCenter.x + fromSize.width / 2f : fromCenter.x - fromSize.width / 2f
            const toX = diagram.direction === Direction.LeftRight ? toCenter.x - toSize.width / 2f : toCenter.x + toSize.width / 2f
            const midX = (fromX + toX) / 2f
            points = [
                { x: fromX, y: fromCenter.y },
                { x: midX, y: fromCenter.y },
                { x: midX, y: toCenter.y },
                { x: toX, y: toCenter.y },
            ]
            labelX = midX
            labelY = (fromCenter.y + toCenter.y) / 2f - options.fontSize
        } else {
            const fromY = diagram.direction === Direction.BottomTop ? fromCenter.y - fromSize.height / 2f : fromCenter.y + fromSize.height / 2f
            const toY = diagram.direction === Direction.BottomTop ? toCenter.y + toSize.height / 2f : toCenter.y - toSize.height / 2f
            const midY = (fromY + toY) / 2f
            points = [
                { x: fromCenter.x, y: fromY },
                { x: fromCenter.x, y: midY },
                { x: toCenter.x, y: midY },
                { x: toCenter.x, y: toY },
            ]
            labelX = (fromCenter.x + toCenter.x) / 2f + options.fontSize
            labelY = midY
        }
        result.push({ from: edge.from, to: edge.to, points: points, label: edge.label, kind: edge.kind, labelX: labelX, labelY: labelY })
    }
    return { edges: result, minX: minX, minY: minY, maxX: maxX, maxY: maxY }
}
