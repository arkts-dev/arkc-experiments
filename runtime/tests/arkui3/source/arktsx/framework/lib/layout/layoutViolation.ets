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

import { DataNode } from "arkui.incremental.runtime"
import { ComponentType } from "../components/types"
import type { ComponentInfo, ComponentNode } from "../components/component"

/** Sub-pixel tolerance: fractional overflows below it are rounding noise, not bugs. */
export const BOUNDS_TOLERANCE: float = 0.5f

/** Window-coordinate rect snapshot, ready for a debug overlay to draw. */
export class LayoutRect {
    readonly x: float
    readonly y: float
    readonly width: float
    readonly height: float

    constructor(x: float, y: float, width: float, height: float) {
        this.x = x
        this.y = y
        this.width = width
        this.height = height
    }
}

/**
 * A single layout correctness problem reported by a node's
 * debugDescribeLayoutViolations(). The concrete class is the violation kind, so
 * the set of kinds is open for extension. Equality is identity only (same kind
 * + same subject nodes) and never includes geometry, so a violation that merely
 * moves across a relayout does not reprint.
 */
export abstract class LayoutViolation {
    readonly nodeId: long
    readonly summary: string

    protected constructor(nodeId: long, summary: string) {
        this.nodeId = nodeId
        this.summary = summary
    }

    /** Same violation? Identity only, geometry never participates. */
    abstract equals(other: LayoutViolation): boolean

    /**
     * String form of the identity [equals] tests, one value per distinct
     * violation. Lets change detection compare collections via a key set
     * instead of pairwise scans.
     */
    abstract identity(): string
}

/** Node's box is larger than the constraints its parent offered it. */
export class ConstraintViolation extends LayoutViolation {
    constructor(nodeId: long, summary: string) {
        super(nodeId, summary)
    }

    override equals(other: LayoutViolation): boolean {
        return other instanceof ConstraintViolation && other.nodeId == this.nodeId
    }

    override identity(): string {
        return `constraint|${this.nodeId}`
    }
}

/** Child does not fit into its parent's padding-aware content box. */
export class ChildOutOfBoundsViolation extends LayoutViolation {
    readonly rect: LayoutRect

    constructor(nodeId: long, summary: string, rect: LayoutRect) {
        super(nodeId, summary)
        this.rect = rect
    }

    override equals(other: LayoutViolation): boolean {
        return other instanceof ChildOutOfBoundsViolation && other.nodeId == this.nodeId
    }

    override identity(): string {
        return `out-of-bounds|${this.nodeId}`
    }
}

/** Two siblings intersect along the main axis of a flow container. Pair is order-normalized. */
export class ChildOverlapViolation extends LayoutViolation {
    readonly otherNodeId: long

    constructor(firstId: long, secondId: long, summary: string) {
        super(firstId < secondId ? firstId : secondId, summary)
        this.otherNodeId = firstId < secondId ? secondId : firstId
    }

    override equals(other: LayoutViolation): boolean {
        return other instanceof ChildOverlapViolation &&
            other.nodeId == this.nodeId && other.otherNodeId == this.otherNodeId
    }

    override identity(): string {
        return `overlap|${this.nodeId}|${this.otherNodeId}`
    }
}

export class TextCroppedHorizontallyViolation extends LayoutViolation {
    readonly rect: LayoutRect

    constructor(nodeId: long, summary: string, rect: LayoutRect) {
        super(nodeId, summary)
        this.rect = rect
    }

    override equals(other: LayoutViolation): boolean {
        return other instanceof TextCroppedHorizontallyViolation && other.nodeId == this.nodeId
    }

    override identity(): string {
        return `text-cropped-x|${this.nodeId}`
    }
}

export class TextCroppedVerticallyViolation extends LayoutViolation {
    readonly rect: LayoutRect

    constructor(nodeId: long, summary: string, rect: LayoutRect) {
        super(nodeId, summary)
        this.rect = rect
    }

    override equals(other: LayoutViolation): boolean {
        return other instanceof TextCroppedVerticallyViolation && other.nodeId == this.nodeId
    }

    override identity(): string {
        return `text-cropped-y|${this.nodeId}`
    }
}

export class TextExceedsMaxLinesViolation extends LayoutViolation {
    constructor(nodeId: long, summary: string) {
        super(nodeId, summary)
    }

    override equals(other: LayoutViolation): boolean {
        return other instanceof TextExceedsMaxLinesViolation && other.nodeId == this.nodeId
    }

    override identity(): string {
        return `text-max-lines|${this.nodeId}`
    }
}

/**
 * Readable widget kind. Node types are products of distinct primes along the
 * class chain and isKind() is a divisibility test, so most-derived kinds must
 * be checked before their base kinds.
 */
export function typeName(node: ComponentNode): string {
    if (node.isKind(ComponentType.TextCoreNode)) return "Text"
    if (node.isKind(ComponentType.ImageCoreNode)) return "Image"
    if (node.isKind(ComponentType.CanvasNode)) return "Canvas"
    if (node.isKind(ComponentType.WindowNode)) return "Window"
    if (node.isKind(ComponentType.GridItemNode)) return "GridItem"
    if (node.isKind(ComponentType.LazyListNode)) return "LazyList"
    if (node.isKind(ComponentType.LazyGridNode)) return "LazyGrid"
    if (node.isKind(ComponentType.LazyNode)) return "Lazy"
    if (node.isKind(ComponentType.MapNode)) return "Map"
    if (node.isKind(ComponentType.SurfaceNode)) return "Surface"
    if (node.isKind(ComponentType.LayeredPaneNode)) return "LayeredPane"
    if (node.isKind(ComponentType.RootNode)) return "Root"
    return "Component"
}

export function describeNode(node: ComponentNode): string {
    return `#${node.id} ${typeName(node)} ` +
        `${Math.round(node.boxWidth)}x${Math.round(node.boxHeight)} ` +
        `at ${Math.round(node.globalX)},${Math.round(node.globalY)}`
}

/**
 * Flutter-style context block for debug error messages: node identity
 * (name/testId/role), debugInfo entries, and the ancestor chain. Debug-only —
 * call from assert thunks or debug logging, never from production code paths.
 */
export function debugNodeContext(node: ComponentNode): string {
    let context = `node ${describeNode(node)}`
    const identity = describeNodeIdentity(node)
    if (identity.length > 0) context += `\n    ${identity}`
    const extraInfo = node.debugInfo()
    if (extraInfo !== undefined) {
        extraInfo.forEach((value: string, key: string) => {
            context += `\n    ${key}: ${value}`
        })
    }
    context += `\n    ancestors: ${describeAncestry(node)}`
    return context
}

function describeNodeIdentity(node: ComponentNode): string {
    const info = componentInfoOf(node)
    const testId = testIdOf(node)
    const parts = new Array<string>()
    if (info !== undefined) {
        if (info.name.length > 0) parts.push(`name=${info.name}`)
        const role = info.role
        if (role !== undefined && role.length > 0) parts.push(`role=${role}`)
    }
    if (testId.length > 0) parts.push(`testId=${testId}`)
    return parts.join(" ")
}

/**
 * The [ComponentInfo] attached to a node, if any (UseComponentInfo). Scans the
 * data-node children rather than a single slot because a node can carry
 * several (UseComponentInfo plus UseTestId); first-wins.
 */
function componentInfoOf(node: ComponentNode): ComponentInfo | undefined {
    let child = node.firstChild
    while (child !== undefined) {
        const extracted = DataNode.extract<ComponentInfo>(ComponentType.ComponentInfoNode, child)
        if (extracted !== undefined) return extracted
        child = child.nextSibling
    }
    return undefined
}

/** The first non-empty testId among a node's data-node children. */
function testIdOf(node: ComponentNode): string {
    let testId = ""
    let child = node.firstChild
    while (child !== undefined) {
        const extracted = DataNode.extract<ComponentInfo>(ComponentType.ComponentInfoNode, child)
        if (extracted !== undefined && testId.length === 0) {
            const candidate = extracted.testId
            if (candidate !== undefined && candidate.length > 0) testId = candidate
        }
        child = child.nextSibling
    }
    return testId
}

/** The `a2uiId` a node renders, when it carries one (see [a2uiIdProps] in arktsx.a2ui). */
function a2uiIdOf(info: ComponentInfo | undefined): string {
    const id = info?.properties?.get("a2uiId")
    return id ?? ""
}

/**
 * The [ComponentInfo] to report a node by. A node can carry several — the
 * framework attaches its own first (a `Flow` under an A2UI `Column`, a
 * `Container` under a nested component), and generated UI attaches the one
 * carrying its own id — so the info that knows an `a2uiId` wins, falling back
 * to the first attached. Without that preference the id a generator needs to
 * find its component is the one dropped.
 */
function reportInfoOf(node: ComponentNode): ComponentInfo | undefined {
    let first: ComponentInfo | undefined = undefined
    let child = node.firstChild
    while (child !== undefined) {
        const info = DataNode.extract<ComponentInfo>(ComponentType.ComponentInfoNode, child)
        if (info !== undefined) {
            if (first === undefined) first = info
            if (a2uiIdOf(info).length > 0) return info
        }
        child = child.nextSibling
    }
    return first
}

/**
 * Names a node the way a *remote* reader can act on: the component name (the
 * A2UI type, on a generated surface), the `a2uiId` of the component it renders
 * when one was attached, its box, and the named components above it. The
 * framework's own #id summaries identify nodes within the tree only — an
 * orchestrator that generated the UI needs this form to find the component it
 * authored. See [layoutProblemsReport].
 */
export function describeNodeForReport(node: ComponentNode): string {
    return `${reportLabelOf(node)} ${Math.round(node.boxWidth)}x${Math.round(node.boxHeight)} in ${describeNamedAncestry(node)}`
}

/**
 * "Text" or "Text[gen-3]" — the part of a node's report identity that does not
 * move: which component it is, and the a2uiId it renders. Whoever asks "is this
 * the same problem as the last pass?" wants this rather than
 * [describeNodeForReport], whose box and ancestry change whenever the node it
 * names is relaid out.
 */
export function reportLabelOf(node: ComponentNode): string {
    const info = reportInfoOf(node)
    const name = info !== undefined && info.name.length > 0 ? info.name : typeName(node)
    return nameWithId(name, a2uiIdOf(info))
}

/** "Column" or "Column[gen-3]" — the a2uiId is what ties a node to a generated component. */
function nameWithId(name: string, a2uiId: string): string {
    return a2uiId.length > 0 ? `${name}[${a2uiId}]` : name
}

/** Named ancestors, outermost first, capped — plain containers carry no name and are skipped. */
function describeNamedAncestry(node: ComponentNode): string {
    const names = new Array<string>()
    const MAX_NAMED_ANCESTORS = 6
    let ancestor = node.parentComponent
    // Depth cap guards a malformed (cyclic) tree; real chains are far shorter.
    let depth = 0
    while (ancestor !== undefined && depth < 64 && names.length < MAX_NAMED_ANCESTORS) {
        const info = reportInfoOf(ancestor)
        if (info !== undefined && info.name.length > 0) {
            names.push(nameWithId(info.name, a2uiIdOf(info)))
        }
        ancestor = ancestor.parentComponent
        depth++
    }
    if (names.length === 0) return "(no named ancestor)"
    names.reverse()
    return names.join(" > ")
}

function describeAncestry(node: ComponentNode): string {
    const names = new Array<string>()
    let ancestor = node.parentComponent
    // Depth cap guards a malformed (cyclic) tree; real chains are far shorter.
    let depth = 0
    while (ancestor !== undefined && depth < 64) {
        names.push(`#${ancestor.id} ${typeName(ancestor)}`)
        ancestor = ancestor.parentComponent
        depth++
    }
    return names.length > 0 ? names.join(" → ") : "(root)"
}

export function snippet(text: string): string {
    const quote = text.length > 16 ? text.substring(0, 16) + "…" : text
    return `"${quote}"`
}

export function describeOverflow(left: float, top: float, right: float, bottom: float): string {
    let description = ""
    if (left > 0) description += ` left ${Math.round(left)}px`
    if (top > 0) description += ` top ${Math.round(top)}px`
    if (right > 0) description += ` right ${Math.round(right)}px`
    if (bottom > 0) description += ` bottom ${Math.round(bottom)}px`
    return `:${description}`
}
