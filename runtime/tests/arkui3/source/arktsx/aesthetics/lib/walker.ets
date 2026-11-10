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

/**
 * Settle-time walker: turns the laid-out framework ComponentNode tree into
 * plain MeasuredBox records for the pure metrics in metrics.ets.
 *
 * Must run on the main rendering thread at a settled frame (the same moment
 * the harness captures goldens). Violations cite the jsonx `id` when the
 * component stamped it into ComponentInfo.properties under "a2uiId".
 */

import {
    Color,
    ComponentHierarchyDumper,
    ComponentInfo,
    ComponentNode,
    ComponentType,
    TextCoreNode
} from "arktsx.ui"
import { DataNode } from "arkui.incremental.runtime"
import { MeasuredBox } from "./types"

const A2UI_ID_PROPERTY: string = "a2uiId"

export class AestheticsWalker {
    /**
     * Collect visible-area boxes for the subtree rooted at `root`.
     * The root itself is included (its box defines the screen geometry).
     */
    static collect(root: ComponentNode): MeasuredBox[] {
        const boxes: MeasuredBox[] = []
        AestheticsWalker.visit(root, root, "", "Root", undefined, undefined, boxes)
        AestheticsWalker.disambiguateSiblingIds(boxes)
        return boxes
    }

    /**
     * Template instantiation reuses the jsonx id for every instance (list
     * items, chat messages), and id-inheritance puts intrinsic texts under
     * their owner's id. Suffix the 2nd+ occurrence within one sibling group
     * so spacing directives pair distinct names ("itemTemplate#2 and
     * itemTemplate#3") instead of "X and X". Boxes are in DFS preorder, so
     * the first occurrence keeps the bare id.
     */
    private static disambiguateSiblingIds(boxes: MeasuredBox[]): void {
        const counts = new Map<string, int>()
        for (let i = 0; i < boxes.length; i++) {
            const b = boxes[i]
            if (b.id === b.path) continue // generated path ids are already unique
            const key = `${b.parentPath}/${b.id}`
            const n = counts.get(key)
            if (n === undefined) {
                counts.set(key, 1)
                continue
            }
            counts.set(key, n + 1)
            boxes[i] = new MeasuredBox(
                `${b.id}#${(n + 1).toString()}`,
                b.kind, b.path, b.parentPath,
                b.x, b.y, b.width, b.height,
                b.visible, b.hasText, b.text, b.label, b.foreground, b.background, b.contrast)
        }
    }

    private static visit(
        node: ComponentNode,
        root: ComponentNode,
        parentPath: string,
        ownPath: string,
        inheritedBackground: Color | undefined,
        inheritedId: string | undefined,
        out: MeasuredBox[]
    ): void {
        const infos = AestheticsWalker.extractInfos(node)
        const a2uiId = AestheticsWalker.extractA2uiId(infos)
        const label = AestheticsWalker.extractLabel(infos, a2uiId)
        const kind = AestheticsWalker.kindName(node, label)

        const ownBackground = AestheticsWalker.ownBackground(node)
        const background = ownBackground !== undefined ? ownBackground : inheritedBackground
        // TextCoreNode.foreground resolves style.color then the ancestor chain
        // (framework default is black); style.foreground is never the text color.
        const foreground = node.foreground
        const isText = node instanceof TextCoreNode
        const text = isText ? (node as TextCoreNode).text : ""
        let contrast: double = 0
        if (isText && background !== undefined) {
            contrast = foreground.contrastWith(background)
        }

        // Text-bearing core nodes that no a2ui component stamped directly
        // (calendar cells, field cores, chart labels — framework-internal
        // texts) inherit the nearest ancestor jsonx id, so contrast
        // violations cite the component the generator can edit. Non-text
        // intrinsic nodes keep their generated path: spacing rules pair
        // siblings, and two boxes sharing an inherited id would read as
        // "set the gap between X and X".
        const boxId = a2uiId !== undefined
            ? a2uiId
            : (isText && inheritedId !== undefined ? inheritedId : ownPath)

        out.push(new MeasuredBox(
            boxId,
            kind,
            ownPath,
            parentPath,
            node.globalX.toDouble(),
            node.globalY.toDouble(),
            node.boxWidth.toDouble(),
            node.boxHeight.toDouble(),
            ComponentHierarchyDumper.computeVisibility(node, root),
            isText,
            text,
            label,
            foreground.toString(),
            background !== undefined ? background.toString() : "",
            contrast
        ))

        let index = 0
        for (const child of AestheticsWalker.componentChildren(node)) {
            const childInfos = AestheticsWalker.extractInfos(child)
            const childId = AestheticsWalker.extractA2uiId(childInfos)
            const childLabel = AestheticsWalker.extractLabel(childInfos, childId)
            // disambiguate same-kind siblings in generated paths
            const childSegment = childId !== undefined
                ? childId
                : `${AestheticsWalker.kindName(child, childLabel)}[${index}]`
            const childOwn = AestheticsWalker.ownBackground(child)
            AestheticsWalker.visit(child, root, ownPath, `${ownPath}/${childSegment}`,
                childOwn !== undefined ? childOwn : background,
                a2uiId !== undefined ? a2uiId : inheritedId, out)
            index++
        }
    }

    /**
     * All ComponentInfo records attached to a node. Framework layout
     * components attach their own (e.g. "Flow" on the node an a2ui Column
     * reuses) before the a2ui one, so several can be present — a first-wins
     * read would lose the a2ui record and its a2uiId.
     */
    private static extractInfos(node: ComponentNode): ComponentInfo[] {
        const infos: ComponentInfo[] = []
        for (let child = node.firstChild; child != undefined; child = child!.nextSibling) {
            const info = DataNode.extract<ComponentInfo>(ComponentType.ComponentInfoNode, child!)
            if (info !== undefined) {
                infos.push(info)
            }
        }
        return infos
    }

    /** The jsonx id: first non-empty a2uiId among all attached infos. */
    private static extractA2uiId(infos: ComponentInfo[]): string | undefined {
        for (let i = 0; i < infos.length; i++) {
            const properties = infos[i].properties
            if (properties === undefined) continue
            const id = properties.get(A2UI_ID_PROPERTY)
            if (id !== undefined && id.length > 0) {
                return id
            }
        }
        return undefined
    }

    /**
     * Kind label: prefer the name of the info that carries the jsonx id (the
     * a2ui-level kind, e.g. "Column" over the framework's "Flow"), else the
     * first attached info's name.
     */
    private static extractLabel(infos: ComponentInfo[], a2uiId: string | undefined): string {
        if (a2uiId !== undefined) {
            for (let i = 0; i < infos.length; i++) {
                const properties = infos[i].properties
                if (properties !== undefined && properties.get(A2UI_ID_PROPERTY) === a2uiId) {
                    return infos[i].name
                }
            }
        }
        return infos.length > 0 ? infos[0].name : ""
    }

    private static ownBackground(node: ComponentNode): Color | undefined {
        // A TextCoreNode's style.color is its *text* color, not a background.
        if (node instanceof TextCoreNode) {
            return undefined
        }
        const color = node.style.color
        if (color.equals(Color.Transparent)) {
            return undefined
        }
        return color
    }

    private static kindName(node: ComponentNode, label: string): string {
        if (label.length > 0) {
            return label
        }
        if (node instanceof TextCoreNode) return "Text"
        return "Component"
    }

    private static componentChildren(node: ComponentNode): ComponentNode[] {
        const children: ComponentNode[] = []
        for (let child = node.firstChild; child != undefined; child = child!.nextSibling) {
            if (child!.isKind(ComponentType.ComponentNode) ||
                child!.isKind(ComponentType.RootNode) ||
                child!.isKind(ComponentType.WindowNode) ||
                child!.isKind(ComponentType.CanvasNode) ||
                child!.isKind(ComponentType.TextCoreNode) ||
                child!.isKind(ComponentType.ImageCoreNode)) {
                children.push(child as ComponentNode)
            }
        }
        return children
    }
}
