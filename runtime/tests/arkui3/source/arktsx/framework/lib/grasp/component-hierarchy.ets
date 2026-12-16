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

import { ComponentNode, ComponentInfo } from "../components/component"
import { ComponentType } from "../components/types"
import { TextCoreNode } from "../components/text"
import { DataNode } from "arkui.incremental.runtime"
import { CommonDrawer } from "../render/drawer"
import { Rectangle } from "arktsx.graphics"
import { Color } from "../graphics/color"
import { SemanticDrawer } from "../accessibility/semantic-drawer"
import { SemanticNodeData, ActionType } from "../accessibility/semantics"
import { debugLayoutProblemsOf } from "../layout/layoutValidation"
import { assert } from 'debug'

interface BoundsObject {
    x: int
    y: int
    width: int
    height: int
}

interface ComponentNodeObject {
    id: string
    type: string
    visible: boolean
    clickable: boolean
    focusable: boolean
    bounds: BoundsObject
    // @SuppressWarnings("optional-interface-property")
    hint?: string
    // @SuppressWarnings("optional-interface-property")
    text?: string
    // @SuppressWarnings("optional-interface-property")
    testId?: string
    // @SuppressWarnings("optional-interface-property")
    backgroundColor?: string
    // @SuppressWarnings("optional-interface-property")
    foregroundColor?: string
    /** One-line layout validation summaries (bounds fit, text fit); omitted when empty. */
    // @SuppressWarnings("optional-interface-property")
    layoutErrors?: string[]
    // @SuppressWarnings("optional-interface-property")
    children?: ComponentNodeObject[]
    /** Set on the dump root object only — see DUMP_SCHEMA_VERSION. */
    // @SuppressWarnings("optional-interface-property")
    schemaVersion?: int
}

/** Version of the JSON dump produced by this class. Bump on any breaking shape change. */
export const DUMP_SCHEMA_VERSION: int = 1

/**
 * ComponentHierarchyDumper - Utility class for dumping component hierarchy to JSON
 *
 * Used by grasp adaptor to get screen hierarchy for remote control.
 *
 * Dump schema v1 (DUMP_SCHEMA_VERSION): the root object of every dump carries
 * `schemaVersion`. Node fields: id, type, visible, clickable, focusable,
 * bounds{x,y,width,height}, optional text/hint/testId/backgroundColor/
 * foregroundColor/children. Consumers that need stable semantics should
 * normalize through testing/selectors.ets flattenDump, which absorbs the
 * known quirks: disabled nodes carry a " (disabled)" suffix on `type`;
 * `text` falls back to `hint`; node ids ("n_<id>") are unstable across runs.
 *
 */
/** Shared empty iterable, so the common no-semantic-errors case allocates nothing for the loop. */
const EMPTY_LAYOUT_ERRORS: string[] = []

export class ComponentHierarchyDumper {
    /**
     * Dump component hierarchy starting from root node.
     * Uses the old heuristic walker (POC hack).
     * Prefer dumpHierarchyWithSemantics() when SemanticDrawer is available.
     */
    static dumpHierarchy(rootNode: ComponentNode, includeInvisible: boolean = false): string {
        const fullTree = ComponentHierarchyDumper.nodeToObject(rootNode, rootNode)
        let resultObj: ComponentNodeObject
        if (includeInvisible) {
            resultObj = fullTree
        } else {
            const visibleNodes = ComponentHierarchyDumper.filterVisibleNodes(fullTree)
            if (visibleNodes.length === 0) {
                return "{}"
            }
            resultObj = visibleNodes[0]
        }
        resultObj.schemaVersion = DUMP_SCHEMA_VERSION
        return JSON.stringify(resultObj, undefined, 2)
    }

    /**
     * Dump component hierarchy using SemanticDrawer for role-based output.
     * Serializes: label, hint, role, bounds, clickable/focusable/visible, colors.
     * Excludes: value, errorMessage, properties, action handlers.
     */
    static dumpHierarchyWithSemantics(
        rootNode: ComponentNode, semanticDrawer: SemanticDrawer, includeInvisible: boolean = false
    ): string {
        const semanticNodes = semanticDrawer.collectSemantics(rootNode)
        const result = ComponentHierarchyDumper.semanticNodesToTree(rootNode, semanticNodes, includeInvisible)
        result.schemaVersion = DUMP_SCHEMA_VERSION
        return JSON.stringify(result, undefined, 2)
    }

    /**
     * Convert SemanticNodeData array to the ComponentNodeObject tree format.
     * Balances semantic data (role, label, isEnabled) with visual data (bounds, colors).
     */
    private static semanticNodesToTree(
        node: ComponentNode, semanticNodes: SemanticNodeData[], includeInvisible: boolean
    ): ComponentNodeObject {
        // Build a map for lookup
        const semanticMap = new Map<long, SemanticNodeData>()
        for (const sn of semanticNodes) {
            semanticMap.set(sn.nodeId, sn)
        }

        return ComponentHierarchyDumper.semanticNodeToObject(node, semanticMap, includeInvisible, node)
    }

    private static semanticNodeToObject(
        node: ComponentNode,
        semanticMap: Map<long, SemanticNodeData>,
        includeInvisible: boolean,
        rootNode: ComponentNode
    ): ComponentNodeObject {
        const semanticData = semanticMap.get(node.id)
        const visible = ComponentHierarchyDumper.computeVisibility(node, rootNode)

        // Type name: from semantic role if available, otherwise from component kind
        let typeName: string
        // @SuppressWarnings("implicit-truthiness")
        if (semanticData && semanticData.role.length > 0) {
            typeName = semanticData.role
        } else {
            typeName = ComponentHierarchyDumper.getComponentTypeName(node.kind)
        }

        // Label/text from semantic data
        const label = semanticData?.label ?? ""
        const hint = semanticData?.hint ?? ""

        // Clickable: semantic actions include Click, or node has pointer handlers
        const hasClickAction = semanticData?.actions.some(
            a => a.actionType === ActionType.Click
        ) ?? false
        const clickable = hasClickAction || node.hasPointerEventHandlers

        // Focusable: from style
        const focusable = node.style.focusable

        // Build the object
        const obj: ComponentNodeObject = {
            id: "n_" + node.id,
            type: typeName,
            visible: visible,
            clickable: clickable,
            focusable: focusable,
            bounds: {
                x: node.globalX.toInt(),
                y: node.globalY.toInt(),
                width: node.boxWidth.toInt(),
                height: node.boxHeight.toInt()
            },
        }

        // Semantic label as type name fallback
        if (label.length > 0 && semanticData?.role === undefined) {
            obj.type = label
        }
        if (label.length > 0) {
            obj.text = label
        }
        if (hint.length > 0 && (label == "")) {
            obj.text = hint
        }

        // Automation id from UseTestId/semantics().testId()
        const testId = semanticData?.testId ?? ""
        if (testId.length > 0) {
            obj.testId = testId
        }

        // Disabled state
        // @SuppressWarnings("implicit-truthiness")
        if (semanticData && !semanticData.isEnabled) {
            obj.type = obj.type + " (disabled)"
        }

        // Color information
        const style = node.style
        if (!style.color.equals(Color.Transparent)) {
            obj.backgroundColor = style.color.toString()
        }
        if (style.foreground) {
            obj.foregroundColor = style.foreground!.toString()
        }

        // Layout validation errors (debug/grasp diagnostics): own problems
        // plus any errors the SemanticDrawer surfaced on this node. The
        // describe pass runs inside the assert thunk so release builds
        // (where it is erased) only pay for the merge below.
        let described: string[] | undefined = undefined
        assert(() => {
            described = debugLayoutProblemsOf(node)
            return true
        })
        const layoutErrors: string[] = described ?? new Array<string>()
        for (const semanticLayoutError of semanticData?.layoutErrors ?? EMPTY_LAYOUT_ERRORS) {
            if (!layoutErrors.includes(semanticLayoutError)) layoutErrors.push(semanticLayoutError)
        }
        if (layoutErrors.length > 0) {
            obj.layoutErrors = layoutErrors
        }

        // Process children — walk component children, filtering by semantic childrenIds
        // so decorative (non-semantic) children are omitted from the dump.
        const allChildren = ComponentHierarchyDumper.getComponentChildren(node)
        const semanticChildIds = semanticData?.childrenIds
        const hasSemanticChildren = semanticChildIds !== undefined && semanticChildIds.length > 0
        const children: ComponentNodeObject[] = []
        for (const child of allChildren) {
            if (hasSemanticChildren && !semanticChildIds.includes(child.id)) {
                continue  // child has no semantic entry (decorative)
            }
            const childObj = ComponentHierarchyDumper.semanticNodeToObject(
                child, semanticMap, includeInvisible, rootNode
            )
            if (includeInvisible || childObj.visible) {
                children.push(childObj)
            }
        }

        if (children.length > 0) {
            obj.children = children
        }

        return obj
    }

    /**
     * Convert component node to serializable object with visibility flag
     */
    private static nodeToObject(node: ComponentNode, rootNode?: ComponentNode): ComponentNodeObject {
        // Compute visibility
        let visible = ComponentHierarchyDumper.computeVisibility(node, rootNode)

        // Get node type name
        const kind = node.kind
        let typeName = ComponentHierarchyDumper.getComponentTypeName(kind)

        // Get text content if available
        let text = ""
        if (node.isKind(ComponentType.TextCoreNode)) {
            const textNode = node as TextCoreNode
            text = textNode.text
            // Escape for JSON (JSON.stringify will handle escaping)
            text = text.split("\"").join("'").split("\n").join(" ")
        }

        // Get component info if attached
        let label = ""
        let hint: string = ""
        let testId: string = ""
        for (let child = node.firstChild; child != undefined; child = child.nextSibling) {
            const info = DataNode.extract<ComponentInfo>(ComponentType.ComponentInfoNode, child)
            // @SuppressWarnings("implicit-truthiness")
            if (info) {
                // Several ComponentInfoNode children can be attached (widget
                // info plus UseTestId with an empty name) — only named infos
                // contribute to the label, any non-empty testId is collected.
                if (info.name.length > 0) {
                    if (label.length > 0)
                        label += ","
                    label += info.name
                }
                if (testId.length === 0 && info.testId !== undefined && info.testId!.length > 0) {
                    testId = info.testId!
                }
                if (hint.length > 0) hint += ","
                // @SuppressWarnings("implicit-truthiness")
                if (info.hint)
                    hint += info.hint
            }
        }
        // Escape label
        label = label.split("\"").join("'").split("\n").join(" ")

        // If we have component info, use it as the type name
        if (label.length > 0) {
            typeName = label
        }

        // Build object
        const obj: ComponentNodeObject = {
            id: "n_" + node.id,
            type: typeName,
            visible: visible,
            clickable: node.hasPointerEventHandlers,
            focusable: node.hasPointerEventHandlers,  // Simplified
            bounds: {
                x: node.globalX.toInt(),
                y: node.globalY.toInt(),
                width: node.boxWidth.toInt(),
                height: node.boxHeight.toInt()
            },
        }

        // Extract color information from component style
        const style = node.style
        if (!style.color.equals(Color.Transparent)) {
            obj.backgroundColor = style.color.toString()
        }
        if (style.foreground) {
            obj.foregroundColor = style.foreground!.toString()
        }

        // Add text if present
        if (text.length > 0) {
            obj.text = text
        }
        if (hint != "") {
            obj.text = hint
        }
        if (testId.length > 0) {
            obj.testId = testId
        }

        // Process children
        const allChildren = ComponentHierarchyDumper.getComponentChildren(node)
        const children: ComponentNodeObject[] = []
        for (let child of allChildren) {
            const childObj = ComponentHierarchyDumper.nodeToObject(child, rootNode)
            children.push(childObj)
        }

        // Add children array if not empty
        if (children.length > 0) {
            obj.children = children
        }

        return obj
    }

    /**
     * Filter visible nodes from a component tree, removing invisible nodes and promoting their children
     */
    private static filterVisibleNodes(node: ComponentNodeObject): ComponentNodeObject[] {
        if (!node.visible) {
            // Node is invisible, skip it and process children
            const result: ComponentNodeObject[] = []
            const children = node.children
            if (children) {
                for (let child of children) {
                    const visibleChildren = ComponentHierarchyDumper.filterVisibleNodes(child)
                    result.push(...visibleChildren)
                }
            }
            return result
        }

        // Node is visible, keep it with filtered children
        const filteredNode: ComponentNodeObject = {
            id: node.id,
            type: node.type,
            visible: node.visible,
            clickable: node.clickable,
            focusable: node.focusable,
            bounds: node.bounds
        }

        if (node.text !== undefined) {
            filteredNode.text = node.text
        }
        if (node.testId !== undefined) {
            filteredNode.testId = node.testId
        }
        if (node.backgroundColor !== undefined) {
            filteredNode.backgroundColor = node.backgroundColor
        }
        if (node.foregroundColor !== undefined) {
            filteredNode.foregroundColor = node.foregroundColor
        }

        const children = node.children
        if (children) {
            const filteredChildren: ComponentNodeObject[] = []
            for (let child of children) {
                const visibleChildren = ComponentHierarchyDumper.filterVisibleNodes(child)
                filteredChildren.push(...visibleChildren)
            }
            if (filteredChildren.length > 0) {
                filteredNode.children = filteredChildren
            }
        }

        return [filteredNode]
    }

    /**
     * Get component type name from kind value
     */
    private static getComponentTypeName(kind: int): string {
        // Check against ComponentType values
        if (kind === ComponentType.RootNode.valueOf()) return "Root"
        if (kind === ComponentType.WindowNode.valueOf()) return "Window"
        if (kind === ComponentType.CanvasNode.valueOf()) return "Canvas"
        if (kind === ComponentType.TextCoreNode.valueOf()) return "Text"
        if (kind === ComponentType.ImageCoreNode.valueOf()) return "Image"
        if (kind === ComponentType.LazyNode.valueOf()) return "Lazy"
        if (kind === ComponentType.LazyListNode.valueOf()) return "List"
        if (kind === ComponentType.LazyGridNode.valueOf()) return "Grid"
        if (kind === ComponentType.SurfaceNode.valueOf()) return "Surface"
        if (kind === ComponentType.LayeredPaneNode.valueOf()) return "LayeredPane"
        if (kind === ComponentType.GridItemNode.valueOf()) return "GridItem"
        if (kind === ComponentType.ItemWrapperNode.valueOf()) return "ItemWrapper"
        if (kind === ComponentType.NativeRendererNode.valueOf()) return "NativeRenderer"
        if (kind === ComponentType.SurfaceProxyNode.valueOf()) return "SurfaceProxy"
        if (kind === ComponentType.StripeNode.valueOf()) return "Stripe"
        if (kind === ComponentType.KnobNode.valueOf()) return "Knob"
        if (kind === ComponentType.TagNode.valueOf()) return "Tag"
        if (kind === ComponentType.ComponentNode.valueOf()) return "Component"
        if (kind === ComponentType.LayoutNode.valueOf()) return "Layout"
        if (kind === ComponentType.PartialStyleNode.valueOf()) return "Style"
        if (kind === ComponentType.CustomListenerNode.valueOf()) return "CustomListener"
        if (kind === ComponentType.TextFragmentNode.valueOf()) return "TextFragment"
        if (kind === ComponentType.ImageFragmentNode.valueOf()) return "ImageFragment"
        if (kind === ComponentType.LazyItemsGroupNode.valueOf()) return "LazyItemsGroup"

        // For unknown types, return generic "Component"
        return "Component"
    }

    /**
     * Get child ComponentNodes from a node
     */
    private static getComponentChildren(node: ComponentNode): ComponentNode[] {
        let children: ComponentNode[] = []
        for (let child = node.firstChild; child != undefined; child = child.nextSibling) {
            // Include only ComponentNode types (not LayoutNode, StyleNode, etc.)
            if (child.isKind(ComponentType.ComponentNode) ||
                child.isKind(ComponentType.RootNode) ||
                child.isKind(ComponentType.WindowNode) ||
                child.isKind(ComponentType.CanvasNode) ||
                child.isKind(ComponentType.TextCoreNode) ||
                child.isKind(ComponentType.ImageCoreNode)) {
                children.push(child as ComponentNode)
            }
        }
        return children
    }

    /**
     * Find WindowNode in the subtree starting from node
     */
    private static findWindowNode(node: ComponentNode): ComponentNode | undefined {
        if (node.isKind(ComponentType.WindowNode)) {
            return node
        }
        for (let child of ComponentHierarchyDumper.getComponentChildren(node)) {
            const windowNode = ComponentHierarchyDumper.findWindowNode(child)
            if (windowNode) {
                return windowNode
            }
        }
        return undefined
    }

    /**
     * Compute whether a component is visible based on style, size, and intersection with root bounds
     */
    static computeVisibility(node: ComponentNode, rootNode?: ComponentNode): boolean {
        // If no root node provided, we can't do intersection test
        if (!rootNode) {
            return true;
        }

        // Find appropriate node for clip bounds (prefer WindowNode)
        let clipNode = rootNode;
        if (!rootNode.isKind(ComponentType.WindowNode)) {
            const windowNode = ComponentHierarchyDumper.findWindowNode(rootNode);
            if (windowNode) {
                clipNode = windowNode;
            } else {
            }
        }

        // Create clip rectangle from clip node bounds in global coordinates
        // Use Rectangle class from arktsx.graphics
        const clipRect = new Rectangle(
            clipNode.globalX,
            clipNode.globalY,
            clipNode.globalX + clipNode.boxWidth,
            clipNode.globalY + clipNode.boxHeight
        )

        // Use CommonDrawer's visibility logic
        return CommonDrawer.computeWillDrawSelf(node, clipRect);
    }
}
