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

import { RuntimeProfiler } from "arkui.incremental.runtime"
import { assert } from 'debug'
import { ComponentNode } from "../components/component"
import { LayeredPaneNode, OrderType } from "../layer/layer"
import { Layouts } from "../layout/layout"
import { debugValidateLayoutTree } from "../layout/layoutValidation"
import { Constraints } from "../layout/constraints"
import { ComponentType } from "../components/types"
import { DamageTracker } from "../render/damage"
import { CommonDrawer } from "../render/drawer"
import { SemanticDrawer } from "../accessibility/semantic-drawer"
import { AccessibilityBridge } from "../accessibility/bridge"

import {
    Canvas,
    ClipMode,
    DamageInfo,
    IRect,
    Platform,
    Rectangle,
    a11ySendEvent,
    getTimestamp,
} from "arktsx.graphics"

export class View {
    private readonly drawer: CommonDrawer
    readonly root: ComponentNode
    /** Walker for a11y queries (screen readers, grasp). Empty object — zero meaningful cost. */
    readonly semanticDrawer: SemanticDrawer = new SemanticDrawer()
    /** Optional a11y bridge. Set by application code to enable screen reader support. */
    a11yBridge: AccessibilityBridge | undefined = undefined
    /**
     * Whether the platform hosts a screen-reader consumer of the a11y tree
     * (Android TalkBack / OHOS Screen Reader). Cached once — desktop platforms
     * have no a11y service, so the per-frame semantic walk is skipped there.
     */
    private readonly a11yEnabled: boolean = Platform.isMobile()

    constructor(window: ComponentNode, headless: boolean = false) {
        this.root = window
        this.headless = headless
        this.drawer = new CommonDrawer(window)
        this.layerCollector = (node: LayeredPaneNode) => {
            this.layerNodes.push(node)

            if (node.implicitOrder == 0) {
                node.implicitOrder = ++this.orderCounter
            }
        }
        // Create and register the a11y bridge — only on platforms that host a
        // screen-reader consumer (Android/OHOS). Desktop/headless has no a11y
        // service and the native AccessibilityTreeHost may be absent, so skip
        // bridge creation there (consistent with the per-frame push guard).
        if (this.a11yEnabled) {
            const bridge = new AccessibilityBridge()
            bridge.register(
                () => true,
                (eventType: int) => {
                    a11ySendEvent(eventType)
                }
            )
            this.a11yBridge = bridge
        }
    }

    layersDirty: boolean = true

    private layerNodes: LayeredPaneNode[] = []
    private orderCounter: int = 0

    private layerCollector: (node: LayeredPaneNode) => void

    // Damage-based partial redraw. The retained backing store now lives natively
    // (GPU render target), so the View records a culled picture into the frame
    // canvas and reports the changed regions via frameDamage(). Regions come
    // from the app-wide DamageTracker, filled at the sites where components
    // become dirty; drawPhase() drains the ones belonging to this window.
    private damageRegions: Rectangle[] = []
    get hasDamagedRegions(): boolean {
        return DamageTracker.current().hasRegionsFor(this.root)
    }
    private fullRedraw: boolean = true
    // One-shot: the next drawPhase must re-record and present the whole frame.
    // Needed after the native surface is recreated (Android pause/resume): a
    // static UI produces no damage, so without this the fresh surface never
    // receives a buffer and shows black.
    private forcedFullRedraw: boolean = false
    private damageScale: float = 1.0f

    forceFullRedraw(): void {
        this.forcedFullRedraw = true
    }
    /**
     * Headless/grasp captures rasterize the recorded picture directly (FrameData),
     * so a culled partial picture would yield a transparent/partial frame. Force
     * a full recording in headless mode; the damage path is a GUI-only concern.
     */
    private readonly headless: boolean

    // Flat registries of nodes that have actual listener callbacks set.
    // Populated during updateGlobals, iterated during layoutPhase/drawPhase
    // instead of recursive tree walks.
    private boundsListenerNodes: ComponentNode[] = []
    private visibleAreaListenerNodes: ComponentNode[] = []

    // Return transformed copy and don't change inner array
    get layers(): ReadonlyArray<LayeredPaneNode> {
        if (this.layersDirty) {
            this.layersDirty = false
            this.layerNodes.splice(0, this.layerNodes.length)
            collectLayersRecursively(this.root, this.layerCollector)
            this.reorderLayers()
        }
        return this.layerNodes
    }

    private reorderLayers(): void {
        this.layerNodes.sort((a, b) => a.implicitOrder - b.implicitOrder)

        const ordered: LayeredPaneNode[] = this.layerNodes
            .filter(node => node.orderType === OrderType.Fixed && node.order > 0)
            .sort((a, b) => a.order - b.order)

        const top: LayeredPaneNode[] = this.layerNodes
            .filter(value => value.orderType == OrderType.OnTop)

        if (ordered.length == 0 && top.length == 0) return

        // Merge layers with different ordering
        let sortedLayers: LayeredPaneNode[] = []
        let i: int = 0
        let o: int = 0
        let lastOI: int = 0

        while (i < this.layerNodes.length) {
            // Merge Fixed if any
            if (o < ordered.length) {
                let orderedNode = ordered[o]
                if (sortedLayers.length + 1 == orderedNode.order || lastOI == orderedNode.order) {
                    lastOI = orderedNode.order // Handle layers with duplicated order
                    sortedLayers.push(ordered[o++])
                    continue
                }
            }

            let node = this.layerNodes[i]
            if (node.orderType == OrderType.Auto) {
                sortedLayers.push(this.layerNodes[i++])
            } else {
                i++ // Skip Fixed and OnTop
            }
        }

        // Add remaining ordered layers
        while (o < ordered.length) {
            sortedLayers.push(ordered[o++])
        }

        // Add top layers
        sortedLayers.push(...top)

        if (sortedLayers.length != this.layerNodes.length) throw new Error("layers reordering is incorrect")

        this.layerNodes = sortedLayers
    }

    layoutPhase(width: int, height: int): void {
        RuntimeProfiler.instance?.layoutEnter()
        let rootComponent = this.root
        let constraints = Constraints.fixed(
            width, height
        )
        Layouts.Box.measure(rootComponent, constraints)
        Layouts.Box.layout(rootComponent, 0, 0)
        rootComponent.updateGlobals(0, 0)
        rootComponent.updateHitBox(0, 0)
        assert(() => {
            debugValidateLayoutTree(rootComponent)
            return true
        })

        // Traverse all layers until new layers not added anymore
        for (const layer of this.layers) {
            Layouts.Box.measure(layer, constraints)
            Layouts.Box.layout(layer, 0, 0)
            layer.updateGlobals(0, 0)
            layer.updateHitBox(0, 0)
            assert(() => {
                debugValidateLayoutTree(layer)
                return true
            })
        }

        // Collect nodes with actual listener callbacks into flat arrays
        this.collectListeners()

        // Iterate only nodes that have bounds callbacks, skipping the rest of the tree
        this.sendOnBoundsChanged()

        // Push the semantic tree to the a11y bridge on platforms with a screen
        // reader (Android/OHOS/iOS). The native cache serves reader queries
        // directly, so the tree is re-serialized only when the semantics
        // actually changed AND a reader is detected consuming it (native query
        // counter moving between frames; see AccessibilityBridge.beginFrame).
        // A semantics change with no detected reader sends a throttled probe
        // event instead of walking the tree. Skipped on desktop, where no a11y
        // service consumes the data.

        if (this.a11yEnabled) {
            const bridge = this.a11yBridge
            if (bridge !== undefined) {
                if (bridge.beginFrame(getTimestamp())) {
                    const semantics = this.semanticDrawer.collectSemantics(this.root)
                    bridge.pushTree(semantics)
                }
                bridge.dispatchActions()
            }
        }

        RuntimeProfiler.instance?.layoutExit()
    }

    /**
     * Record the frame into `canvas`. Returns whether anything was drawn:
     * a frame with neither a dirty root nor damage regions draws nothing, and
     * the caller must not present it — natively an empty damage set is
     * treated as a full redraw (the retained surface is cleared and the
     * picture replayed), so presenting an empty picture would flash the
     * whole surface black.
     */
    drawPhase(canvas: Canvas): boolean {
        RuntimeProfiler.instance?.drawEnter()
        this.damageScale = canvas.xscale

        this.fullRedraw = this.root.dirty || this.headless || this.forcedFullRedraw
        this.forcedFullRedraw = false
        let drawn: boolean
        if (this.fullRedraw) {
            // The full pass repaints everything, so this window's queued
            // regions are covered; drop them (other windows keep theirs).
            DamageTracker.current().clearRegions(this.root)
            this.damageRegions = []
            this.draw(canvas, this.root)
            for (const layer of this.layers) {
                this.draw(canvas, layer)
            }
            drawn = true
        } else {
            // Culled recording: clip to each damage region so the component tree
            // walk skips nodes outside the changed area, then restore. The picture
            // is replayed once natively over the retained surface (which is first
            // cleared over those same physical regions by the native redrawer).
            this.damageRegions = DamageTracker.current().takeRegions(this.root)
            // Snap each region OUTWARD to whole logical pixels, so the recording
            // clip below covers exactly the pixels the native redrawer clears —
            // that clear is computed from these same rects, scaled and rounded.
            // A fractional edge leaves a row or column that one side paints and
            // the other does not, which shows as a hairline along the boundary on
            // every partially-redrawn frame (and only on those).
            for (let i = 0; i < this.damageRegions.length; i++) {
                const region = this.damageRegions[i]
                region.left = Math.floor(region.left).toFloat()
                region.top = Math.floor(region.top).toFloat()
                region.right = Math.ceil(region.right).toFloat()
                region.bottom = Math.ceil(region.bottom).toFloat()
            }
            if (this.damageRegions.length === 0) {
                // The gate passed for a non-damage reason (needDraw/inspector/
                // profiler) but nothing changed — no picture, no present.
                drawn = false
            } else {
                for (let i = 0; i < this.damageRegions.length; i++) {
                    const rect = this.damageRegions[i]
                    canvas.save()
                    canvas.clipRect(rect.left, rect.top, rect.right, rect.bottom, ClipMode.INTERSECT, true)
                    this.drawer.draw(canvas, this.root, rect)
                    // LayeredPane children are skipped by the root tree walk
                    // (excluded from cachedComponents) and painted separately —
                    // cull them against the same rect so damage inside a layer
                    // is repainted, not just cleared.
                    for (const layer of this.layers) {
                        this.drawer.draw(canvas, layer, rect)
                    }
                    canvas.restore()
                }
                drawn = true
            }
        }

        // Iterate only nodes that have visible area callbacks
        this.sendVisibleAreaChanged()
        RuntimeProfiler.instance?.drawExit()
        return drawn
    }

    /**
     * Report the damage for the frame recorded by the last {@link drawPhase} call.
     * Converts the logical damage rects to physical integer rects using the scale
     * captured from the recording canvas (equal to the redrawer's density/scale),
     * so the native redrawer can clear exactly those regions of its retained surface.
     */
    frameDamage(): DamageInfo {
        const rects: IRect[] = []
        const scale = this.damageScale
        for (let i = 0; i < this.damageRegions.length; i++) {
            const r = this.damageRegions[i]
            // Round OUTWARD, so the integer rect always CONTAINS the logical one.
            // Rounding inward (ceil the origin, floor the far edge) shrinks every
            // damage rect to its interior and leaves a one-pixel stale border the
            // native redrawer never clears or repaints — a hairline at each region
            // boundary, on any surface that repaints.
            rects.push(IRect.create(
                Math.floor(r.left * scale).toInt(),
                Math.floor(r.top * scale).toInt(),
                Math.ceil(r.right * scale).toInt(),
                Math.ceil(r.bottom * scale).toInt()
            ))
        }
        return new DamageInfo(this.fullRedraw, rects)
    }

    /**
     * Enable a11y click routing through the app's pointer event system.
     *
     * When an a11y service triggers a Click action on a node, the bridge
     * calls {@link AccessibilityBridge.onDispatchClick} with the node's center
     * coordinates. This method wires that callback to the app's onClick handler.
     *
     * @param onClickDispatch  Callback that synthesizes a click at the given
     *                         coordinates. Typically calls WindowDrawer.onClick().
     */
    enableA11yClickRouting(onClickDispatch: (x: int, y: int) => void): void {
        const bridge = this.a11yBridge
        if (bridge !== undefined) {
            bridge.onDispatchClick = (_nodeId: long, x: int, y: int) => {
                onClickDispatch(x, y)
            }
        }
    }

    private draw(canvas: Canvas, node: ComponentNode): void {
        let screenRect = Rectangle.makeWH(this.root.boxWidth.toFloat(), this.root.boxHeight.toFloat())
        this.drawer.draw(canvas, node, screenRect)
    }

    /**
     * Walk the component tree once and collect nodes that have actual listener
     * callbacks (onBoundsChange/onMove/onResize and onVisibleAreaChange) into
     * flat arrays. This replaces per-frame recursive tree walks with a single
     * collection pass followed by flat iteration.
     */
    private collectListeners(): void {
        this.boundsListenerNodes.splice(0, this.boundsListenerNodes.length)
        this.visibleAreaListenerNodes.splice(0, this.visibleAreaListenerNodes.length)
        collectListenersRecursively(this.root, this.boundsListenerNodes, this.visibleAreaListenerNodes)
        for (const layer of this.layers) {
            collectListenersRecursively(layer, this.boundsListenerNodes, this.visibleAreaListenerNodes)
        }
    }

    private sendOnBoundsChanged(): void {
        const nodes = this.boundsListenerNodes
        for (let i = 0; i < nodes.length; i++) {
            nodes[i].sendOnBoundsChanged()
        }
    }

    private sendVisibleAreaChanged(): void {
        const nodes = this.visibleAreaListenerNodes
        for (let i = 0; i < nodes.length; i++) {
            nodes[i].sendVisibleAreaChanged()
        }
    }
}

function collectLayersRecursively(node: ComponentNode, collector: (node: LayeredPaneNode) => void): void {
    if (node.hasDescendantLayers) {
        for (let child = node.firstChild; child != undefined; child = child!.nextSibling) {
            if (child!.isKind(ComponentType.WindowNode)) continue
            if (child!.isKind(ComponentType.LayeredPaneNode)) collector(child as LayeredPaneNode)
            if (child!.isKind(ComponentType.ComponentNode)) {
                collectLayersRecursively(child as ComponentNode, collector)
            }
        }
    }
}

/**
 * Walk the tree and collect nodes that have actual listener callbacks.
 * Unlike the old recursive send functions, this only visits nodes with
 * the HasBoundsListeners/HasVisibleAreaListeners flag, and among those,
 * only records the ones that have their own direct callback (not just
 * descendant listeners).
 */
function collectListenersRecursively(
    node: ComponentNode,
    boundsNodes: ComponentNode[],
    visibleAreaNodes: ComponentNode[]
): void {
    if (node.hasBoundsListeners) {
        // This node or a descendant has bounds listeners.
        // Only record if this node itself has a callback.
        const style = node.style
        if (style.onBoundsChange || style.onMove || style.onResize) {
            boundsNodes.push(node)
        }
    }
    if (node.hasVisibleAreaListeners) {
        // Only record if this node itself has the callback
        if (node.style.onVisibleAreaChange) {
            visibleAreaNodes.push(node)
        }
    }

    // Recurse to find descendant listeners. The listener flags aggregate
    // upward in incrementalUpdateDone, so a child without either flag has no
    // listeners anywhere in its subtree — walking it is wasted per-frame work.
    for (let child = node.firstChild; child != undefined; child = child!.nextSibling) {
        if (child!.isKind(ComponentType.ComponentNode)) {
            const componentChild = child as ComponentNode
            if (componentChild.hasBoundsListeners || componentChild.hasVisibleAreaListeners) {
                collectListenersRecursively(componentChild, boundsNodes, visibleAreaNodes)
            }
        }
    }
}
