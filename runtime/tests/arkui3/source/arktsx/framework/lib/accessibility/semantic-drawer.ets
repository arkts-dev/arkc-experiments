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

/** On-demand walker over the IncrementalNode tree — returns a flat SemanticNodeData[]. */

import {
    DataNode,
    IncrementalNode,
} from "arkui.incremental.runtime"

import {
    ComponentNode,
    ComponentInfo,
} from "../components/component"

import { TextCoreNode } from "../components/text"
import { ComponentType } from "../components/types"
import { debugLayoutProblemsOf } from "../layout/layoutValidation"
import { assert } from 'debug'

import {
    ActionType,
    Role,
    SemanticAction,
    SemanticNodeData,
} from "./semantics"

// ---- Helpers --------------------------------------------------------------

/**
 * Axis-aligned clip region used to prune semantics the user cannot see.
 * Mirrors the draw phase: a `clippable` node (scroll viewports, surfaces)
 * confines its subtree to its own bounds, and nodes outside the region are
 * not painted — so they must not appear as actionable semantics either.
 * Zero-area nodes are tested as points so empty wrappers keep their place.
 */
class ClipRegion {
    readonly left: number
    readonly top: number
    readonly right: number
    readonly bottom: number

    constructor(left: number, top: number, right: number, bottom: number) {
        this.left = left
        this.top = top
        this.right = right
        this.bottom = bottom
    }

    static around(x: number, y: number, width: number, height: number): ClipRegion {
        return new ClipRegion(x, y, x + width, y + height)
    }

    contains(x: number, y: number, width: number, height: number): boolean {
        return x <= this.right && x + width >= this.left && y <= this.bottom && y + height >= this.top
    }

    intersect(x: number, y: number, width: number, height: number): ClipRegion {
        return new ClipRegion(
            Math.max(this.left, x),
            Math.max(this.top, y),
            Math.min(this.right, x + width),
            Math.min(this.bottom, y + height)
        )
    }
}

interface ChildList {
    info: ComponentInfo | undefined
    testId: string
    components: ComponentNode[]
}

function analyzeChildList(node: IncrementalNode): ChildList {
    let info: ComponentInfo | undefined = undefined
    let testId: string = ""
    const components: ComponentNode[] = []
    let child = node.firstChild
    while (child !== undefined) {
        // Several ComponentInfoNode children can be attached to one component
        // (the widget's own info plus UseTestId) — first-wins for info, but
        // scan them all so a testId on the second one is not lost.
        const extracted = DataNode.extract<ComponentInfo>(ComponentType.ComponentInfoNode, child)
        if (extracted !== undefined) {
            if (info === undefined) {
                info = extracted
            }
            if (testId.length === 0 && extracted.testId !== undefined && extracted.testId!.length > 0) {
                testId = extracted.testId!
            }
        }
        // WindowNode children are walked as transparent groups: callers pass
        // either the window's content (a11y bridge) or the tree root (grasp
        // screen dump) — dropping windows here emptied the semantic map for
        // the latter and the whole dump lost roles, labels and text.
        if (child.isKind(ComponentType.ComponentNode) ||
            child.isKind(ComponentType.WindowNode)) {
            components.push(child as ComponentNode)
        }
        child = child.nextSibling
    }
    return { info, testId, components }
}

// ---- Component name → role mapping (derived from existing UseComponentInfo) ----

/**
 * Maps ComponentInfo.name (set by every component via UseComponentInfo)
 * to an accessibility role. This avoids adding `role` fields to every
 * component file — we use the name data that already exists.
 */
const COMPONENT_NAME_TO_ROLE: Map<string, string> = new Map<string, string>([
    ["Button", Role.BUTTON],
    ["Text", Role.TEXT],
    ["TextField", Role.TEXT_FIELD],
    ["TextFieldCore", Role.TEXT],
    ["Image", Role.IMAGE],
    ["Icon", Role.IMAGE],
    ["ImageFragment", Role.IMAGE],
    ["TextFragment", Role.TEXT],
    ["Checkbox", Role.CHECKBOX],
    ["RadioButton", Role.RADIO_BUTTON],
    ["Switch", Role.SWITCH],
    ["Slider", Role.SLIDER],
    ["ProgressBar", Role.PROGRESS_BAR],
    ["CircularProgress", Role.PROGRESS_BAR],
    ["Card", Role.GROUP],
    ["Surface", Role.GROUP],
    ["VBox", Role.GROUP],
    ["Blockquote", Role.GROUP],
    ["Stepper", Role.GROUP],
    ["ComboBox", Role.DROPDOWN],
    ["ComboBoxEditable", Role.TEXT_FIELD],
    ["Select", Role.DROPDOWN],
    ["Dropdown", Role.DROPDOWN],
    ["Divider", Role.SEPARATOR],
    ["Canvas", Role.IMAGE],
    ["ScrollBar", Role.SCROLL_BAR],
    ["Spacer", Role.NONE],
    ["HorizontalGlue", Role.NONE],
    ["VerticalGlue", Role.NONE],
    ["HorizontalSpace", Role.NONE],
    ["VerticalSpace", Role.NONE],
    ["Dot", Role.NONE],
    ["AnimatedContent", Role.GROUP],
    ["AnimatedVisibility", Role.GROUP],
])

// ---- SemanticDrawer -------------------------------------------------------

/** Shared empty stand-in so release builds (assert-erased) allocate nothing per node. */
const EMPTY_LAYOUT_ERRORS: string[] = []

export class SemanticDrawer {
    /**
     * Collect the full semantic tree as a flat node list.
     * Returns ALL nodes (parent + descendants) so the binary serializer
     * can encode the complete tree. Children of the root Window are
     * the entry points; each subtree is flattened recursively.
     */
    collectSemantics(root: ComponentNode): SemanticNodeData[] {
        const result: SemanticNodeData[] = []
        const list = analyzeChildList(root)
        const children = list.components
        for (const child of children) {
            const subtree = this.walk(child, undefined)
            for (const node of subtree) {
                result.push(node)
            }
        }
        return result
    }

    collectNodeSemantics(root: ComponentNode, targetId: long): SemanticNodeData | undefined {
        const list = analyzeChildList(root)
        const children = list.components
        for (const child of children) {
            if (child.id === targetId) {
                const subtree = this.walk(child, undefined)
                return subtree.length > 0 ? subtree[0] : undefined
            }
            const found = this.collectNodeSemantics(child, targetId)
            if (found !== undefined) {
                return found
            }
        }
        return undefined
    }

    /**
     * Walk a ComponentNode subtree, pruned to `clip` (the visible region).
     * Returns a flat array: [self, descendant1, descendant2, ...].
     * Returns empty array [] if the node is decorative (no role, no actions,
     * no semantic children) or fully clipped away.
     *
     * Clipping follows the draw phase: a node outside the clip is not drawn
     * (its descendants survive only if they overflow into the visible region
     * and the node is not `clippable`); a `clippable` node additionally
     * confines its whole subtree to its own bounds, like a scroll viewport.
     */
    private walk(node: ComponentNode, clip: ClipRegion | undefined): SemanticNodeData[] {
        const list = analyzeChildList(node)
        const info = list.info
        const testId = list.testId
        const childNodes = list.components

        const nodeClip = clip !== undefined && !clip.contains(node.globalX, node.globalY, node.boxWidth, node.boxHeight)
        if (nodeClip && node.style.clippable) return []
        const childClip = node.style.clippable
            ? (clip !== undefined
                ? clip.intersect(node.globalX, node.globalY, node.boxWidth, node.boxHeight)
                : ClipRegion.around(node.globalX, node.globalY, node.boxWidth, node.boxHeight))
            : clip

        const role = this.getRole(info)

        // Walk children — collect their flat node lists
        const semanticChildren: SemanticNodeData[] = []
        const allDescendantNodes: SemanticNodeData[] = []

        for (const child of childNodes) {
            const childResults = this.walk(child, childClip)
            if (childResults.length > 0) {
                semanticChildren.push(childResults[0])  // self is always first
                // Add child AND all its descendants to the flat list
                for (const desc of childResults) {
                    allDescendantNodes.push(desc)
                }
            }
        }

        // Build self
        const label = this.getLabel(info, node, childNodes)
        const hint = info?.hint ?? ""
        const value = info?.value ?? ""
        const actions = this.getActions(info, node, label)
        const childrenIds: long[] = []
        for (const child of semanticChildren) {
            childrenIds.push(child.nodeId)
        }

        // Layout validation errors (debug/grasp diagnostics) for this node.
        // With merge policies removed, errors no longer bubble up from
        // absorbed children — each node reports only its own problems.
        // Inside the assert thunk so the per-node describe pass (arrays plus
        // child traversal) is erased in release builds.
        let layoutErrors: string[] = EMPTY_LAYOUT_ERRORS
        assert(() => {
            layoutErrors = debugLayoutProblemsOf(node)
            return true
        })

        // Filter: decorative nodes with nothing to present are omitted.
        // A node tagged with a testId always survives — dropping it would
        // make the id unselectable.
        if (role.length === 0 && actions.length === 0 && childrenIds.length === 0 && testId.length === 0) {
            return []
        }

        // Outside the clip and not confining: self is not drawn — only
        // descendants that overflow back into the visible region survive.
        if (nodeClip) {
            return allDescendantNodes
        }

        const self: SemanticNodeData = {
            nodeId: node.id,
            role: role,
            testId: testId,
            label: label,
            value: value,
            hint: hint,
            errorMessage: info?.errorMessage ?? "",
            isEnabled: info?.isEnabled ?? true,
            isRequired: info?.isRequired ?? false,
            isInvalid: info?.isInvalid ?? false,
            isChecked: this.getIsChecked(role, value),
            textDirection: info?.textDirection ?? 0,
            bounds: { x: node.globalX, y: node.globalY, width: node.boxWidth, height: node.boxHeight },
            actions: actions,
            headingLevel: info?.headingLevel ?? 0,
            layoutErrors: layoutErrors.length > 0 ? layoutErrors : undefined,
            childrenIds: childrenIds,
            virtualChildCount: 0,
            properties: info?.properties ?? new Map<string, string>(),
        }

        // Return self first, followed by all descendants (flat order)
        const result: SemanticNodeData[] = [self]
        for (const desc of allDescendantNodes) {
            result.push(desc)
        }
        return result
    }

    /**
     * Resolve accessibility role from ComponentInfo data.
     *   1. Explicit info.role (can be "" for hidden)
     *   2. Derived from info.name — components already set this via UseComponentInfo
     *   3. Default: NONE (decorative, filtered unless has children/actions)
     */
    private getRole(info: ComponentInfo | undefined): string {
        if (info !== undefined) {
            const r = info.role
            if (r !== undefined) {
                return r  // Trust explicit value, even "" (set by hidden())
            }
            if (info.name.length > 0) {
                const role = COMPONENT_NAME_TO_ROLE.get(info.name)
                if (role !== undefined) return role
            }
        }
        return Role.NONE
    }

    /**
     * Resolve isChecked from role + value. Checkable roles (checkbox, switch, radio)
     * use value "1" for checked and "0" or "" for unchecked. All other roles return false.
     */
    private getIsChecked(role: string, value: string): boolean {
        if (role === "checkbox" || role === "togglebutton" || role === "radiobutton") {
            return value === "1"
        }
        return false
    }

    private getLabel(info: ComponentInfo | undefined, node: ComponentNode,
                     childNodes: ComponentNode[]): string {
        // Priority: actual text content > component type name > empty
        // 1. Auto-derive from TextCoreNode (the actual rendered text)
        if (node.isKind(ComponentType.TextCoreNode)) {
            const textNode = node as TextCoreNode
            if (textNode.text.length > 0) {
                return textNode.text
            }
        }
        // 2. Auto-derive from onClick container's text children
        if (node.style.onClick) {
            for (const child of childNodes) {
                if (child.isKind(ComponentType.TextCoreNode)) {
                    const textNode = child as TextCoreNode
                    if (textNode.text.length > 0) {
                        return textNode.text
                    }
                }
            }
        }
        // 3. Fall back to component type name set via UseComponentInfo
        if (info !== undefined) {
            const n = info.name
            if (n.length > 0) return n
        }
        return ""
    }

    private getActions(info: ComponentInfo | undefined, node: ComponentNode,
                       label: string): SemanticAction[] {
        if (info !== undefined) {
            const a = info.actions
            if (a !== undefined && a.length > 0) {
                return a
            }
        }
        // Auto-derive Click from onClick.
        // No handler is set here — the AccessibilityBridge.onDispatchClick
        // fallback synthesizes a PointerEvent at the node's center and
        // routes it through the normal pointer event pipeline.
        if (node.style.onClick) {
            const actionLabel = label.length > 0 ? label : "Activate"
            return [{
                label: actionLabel,
                actionType: ActionType.Click,
            }]
        }
        return []
    }
}
