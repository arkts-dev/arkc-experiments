/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
import { memo, memo_intrinsic } from 'arkui.incremental.runtime.annotations'
import {
    DataNode,
    IncrementalNode,
    NodeAttach,
    ReadableState,
    contextNode,
    rememberMutableState,
    scheduleCallback,
} from "arkui.incremental.runtime"
import {
    TextInputEvent,
    KeyboardEvent,
    PointerEvent,
    MultiPointerEvent,
    Rect,
    getTimestamp,
} from "arktsx.graphics"
import {
    GestureOrEvent,
    GestureType,
    PointerEventWithGesture,
    PinchGestureFilter,
    RotateGestureFilter,
    TranslateGestureFilter,
    SwipeGestureFilter,
    PinchInfo,
    RotateInfo,
    ShiftInfo,
    SwipeInfo,
    PinchGesture,
    RotateGesture,
    TranslateGesture,
    SwipeGesture,
    DropData
} from "../gestures"
import {
    appendDefinedStyle,
    Style,
    ComponentStyle,
    ComponentEventType,
    ComponentEvent,
    ComponentVisibleAreaChangedEvent,
    ComponentBoundsChangedEvent,
} from "./style"
import { ComponentType } from "./types"
import { Color } from "../graphics/color"
import { VisualTransforms } from "../graphics/transforms"
import { Layout, Layouts } from "../layout/layout"
import { SizePolicy } from "../layout/policy"
import { setNodeSizeAsIs } from '../layout/utils'
import { DamageTracker } from "../render/damage"
import { ComponentDrawer, Drawer } from "../render/drawer"
import { Placeable, Measurable, MeasurableChild } from "../layout/easyLayout"
import type { SemanticAction, SemanticConfig } from "../accessibility/semantics"
import { SemanticsDirtyTracker } from "../accessibility/semanticsDirty"
import { HapticScene } from "../haptics/hapticScene"
import { Constraints } from "../layout/constraints"
import { ConstraintViolation, LayoutViolation, BOUNDS_TOLERANCE, describeNode } from "../layout/layoutViolation"
import { opacity } from "../graphics/filters"
import { similar } from '../utils'

@memo
export function UseStyle(style?: Style): void {
    // @SuppressWarnings("implicit-truthiness")
    if (style) {
        const parent = ComponentNode.byContext('UseStyle')
        // @SuppressWarnings("redundant-non-null-assertion")
        DataNode.attach(ComponentType.PartialStyleNode, style!, () => {
            parent.invalidateStyle()
            // onClick feeds the auto-derived Click action and clippable prunes
            // semantics to the clip region — a style carrying either changes
            // the semantic tree even when nothing moves on screen.
            // @SuppressWarnings("redundant-non-null-assertion")
            if (style!.onClick !== undefined || style!.clippable !== undefined) {
                SemanticsDirtyTracker.current().markDirty()
            }
        })
    }
}

@memo
export function UseOpacity(value: double = 1): void {
    if (value < 1) UseStyle({
        filters: opacity(value)
    })
}

@memo
export function UseLayout(layout: Layout): void {
    const component = ComponentNode.byContext('UseLayout')
    DataNode.attach(ComponentType.LayoutNode, layout, () => component.invalidateLayout())
}

export interface ComponentInfo {
    name: string
    // @SuppressWarnings("optional-interface-property")
    hint?: string
    /** Stable identifier for UI automation/testing. Surfaced in hierarchy dumps; not used for layout or a11y. */
    // @SuppressWarnings("optional-interface-property")
    testId?: string
    // ---- A11y fields (extended for SemanticDrawer + grasp) ----
    // @SuppressWarnings("optional-interface-property")
    role?: string              // ROLE_* constant or custom string
    // @SuppressWarnings("optional-interface-property")
    value?: string             // current state text (e.g., "checked", "75%")
    // @SuppressWarnings("optional-interface-property")
    actions?: SemanticAction[]
    // @SuppressWarnings("optional-interface-property")
    isEnabled?: boolean
    // @SuppressWarnings("optional-interface-property")
    isRequired?: boolean
    // @SuppressWarnings("optional-interface-property")
    isInvalid?: boolean
    // @SuppressWarnings("optional-interface-property")
    errorMessage?: string
    // @SuppressWarnings("optional-interface-property")
    textDirection?: int        // TextDirection enum value
    // @SuppressWarnings("optional-interface-property")
    headingLevel?: int
    // @SuppressWarnings("optional-interface-property")
    properties?: Map<string, string>
}

@memo
export function UseComponentInfo(info: ComponentInfo): void {
    ComponentNode.byContext('UseComponentInfo')
    DataNode.attach(ComponentType.ComponentInfoNode, info, () => SemanticsDirtyTracker.current().markDirty())
}

/** Attach a stable automation id to the enclosing component. Call inside a component's content closure. */
@memo
export function UseTestId(testId: string): void {
    ComponentNode.byContext('UseTestId')
    DataNode.attach(ComponentType.ComponentInfoNode, { name: "", testId: testId } as ComponentInfo,
        () => SemanticsDirtyTracker.current().markDirty())
}

@memo
export function UseSemantics(config: SemanticConfig): void {
    // Always attached — a11y clients (screen readers, grasp) may connect after tree is built.
    // The SemanticDrawer (walker) is the lazy part, created on first client access.
    UseComponentInfo({
        name: config.name,
        hint: config.hint,
        testId: config.testId,
        role: config.role,
        value: config.value,
        actions: config.actions,
        isEnabled: config.isEnabled,
        isRequired: config.isRequired,
        isInvalid: config.isInvalid,
        errorMessage: config.errorMessage,
        textDirection: config.textDirection.valueOf(),
        headingLevel: config.headingLevel,
        properties: config.properties,
    })
}

@memo
export function Component(
    style?: Style,
    @memo
    content?: () => void
): void {
    NodeAttach(() => new ComponentNode(), () => {
        // @SuppressWarnings("redundant-non-null-assertion", "implicit-truthiness")
        if (style) UseStyle(style!)
        content?.()
    })
}

function collect<T>(node: IncrementalNode, accept: (node: IncrementalNode) => boolean): T[] {
    let components: T[] = []
    // @SuppressWarnings("redundant-non-null-assertion")
    for (let child = node.firstChild; child != undefined; child = child!.nextSibling) {
        // @SuppressWarnings("redundant-non-null-assertion")
        if (accept(child!)) {
            // @SuppressWarnings("unchecked-cast")
            components.push(child as T)
        }
    }
    return components
}

function isComponent(node: IncrementalNode): boolean {
    return node.isKind(ComponentType.ComponentNode)
        && !node.isKind(ComponentType.LayeredPaneNode)
        && !node.isKind(ComponentType.WindowNode)
}
export class ComponentNode extends IncrementalNode implements Placeable, Measurable, MeasurableChild {

    /**
     * Returns the component node of the current call site,
     * so that a component being built can be reached from inside its content closure.
     * @param callsite - optional description of a call site to use in exception
     * @returns the component node of the call site
     * @throws Error with the given description if the call site is not inside a component
     */
    @memo_intrinsic
    static byContext(callsite?: string): ComponentNode {
        return contextNode<ComponentNode>(ComponentType.ComponentNode, callsite)
    }

    protected _drawer: Drawer
    public get drawer(): Drawer { return this._drawer }
    getDrawerOrDefault(): Drawer {
        // _drawer is always assigned in the constructor
        return this.drawer
    }
    private static idHandler: long = 0
    id: long = 0
    private computedStyle: ComponentStyle = new ComponentStyle()
    get style(): ComponentStyle {
        return this.computedStyle
    }
    private _flags = 0

    private isLayoutValid: boolean = true
    private cachedLayout: Layout = Layouts.Free
    boxWidth: float = 0
    boxHeight: float = 0
    private _globalX: float = 0
    private _globalY: float = 0
    private _localX: float = 0
    private _localY: float = 0

    // Store last constraints for change detection
    lastConstraints?: Constraints

    private prevWidth = 0.0
    private prevHeight = 0.0
    private prevLocalX = 0.0
    private prevLocalY = 0.0
    private prevGlobalX = 0.0
    private prevGlobalY = 0.0

    discarded: boolean = false
    public hasPointerEventHandlers: boolean = false

    private childrenHitBoxLeft = 0
    private childrenHitBoxRight = 0
    private childrenHitBoxTop = 0
    private childrenHitBoxBottom = 0

    // Visible area
    visibleX: int = 0
    visibleY: int = 0
    visibleWidth: int = 0
    visibleHeight: int = 0
    prevVisibleX: int = 0
    prevVisibleY: int = 0
    prevVisibleWidth: int = 0
    prevVisibleHeight: int = 0

    private componentResponseArea?: Float32Array[]

    handlingOrder: (recognizedEvents : GestureOrEvent[]) => GestureOrEvent[] = (recognizedEvents : GestureOrEvent[]) => recognizedEvents
    priorities: Set<GestureType> = new Set<GestureType>()
    parallelPriorities: Set<GestureType> = new Set<GestureType>()

    get globalX(): float {
        return this._globalX
    }
    get globalY(): float {
        return this._globalY
    }

    setGlobalPosition(x: float, y: float): void {
        this._globalX = x
        this._globalY = y
    }

    get localX(): float {
        return this._localX
    }

    get localY(): float {
        return this._localY
    }

    setLocalPosition(x: float, y: float): void {
        this._localX = x
        this._localY = y
    }

    // Currently not used in Koala
    marginWidth: float = 0
    marginHeight: float = 0

    private cachedComponents?: ReadonlyArray<ComponentNode>
    private cachedComponentsZSorted?: ReadonlyArray<ComponentNode>

    constructor(type: int = 1) {
        super(type * ComponentType.ComponentNode)
        this.onChildInserted = (node: IncrementalNode) => { this.onChildChanged(node) }
        this.onChildRemoved = (node: IncrementalNode) => { this.onChildChanged(node) }
        ComponentNode.idHandler++
        this.id = ComponentNode.idHandler
        this._drawer = new ComponentDrawer()

        scheduleCallback(() => {
            this.style.onAppear?.(new ComponentEvent(ComponentEventType.Appeared, getTimestamp()))
        })
    }

    get components(): ReadonlyArray<ComponentNode> {
        let cached = this.cachedComponents
        // @SuppressWarnings("implicit-truthiness")
        if (!cached) {
            cached = collect<ComponentNode>(this, isComponent)
            this.cachedComponents = cached
            this.onComponentsChanged(cached)
        }
        return cached
    }

    get componentsInZOrder(): ReadonlyArray<ComponentNode> {
        let cached = this.cachedComponentsZSorted
        // @SuppressWarnings("implicit-truthiness")
        if (!cached) {
            // Copy first: layout reads `components` in composition order and must
            // stay untouched. Z-order is paint/hit order only.
            const sorted = this.components.slice()
            // Stable sort by z-index. Array.sort is stable (ES2019+), so equal
            // z-index (the all-zero default) keeps composition order.
            sorted.sort((a, b) => (a.style.zIndex ?? 0) - (b.style.zIndex ?? 0))
            cached = sorted
            this.cachedComponentsZSorted = sorted
        }
        return cached
    }

    /**
     * Drops the cached z-ordered child view. Called when a child's z-index changes,
     * which reorders paint/hit order without the child set itself changing.
     */
    public invalidateComponentsOrder(): void {
        this.cachedComponentsZSorted = undefined
    }

    public transform(): VisualTransforms | undefined {
        const transforms = this.style.transforms
        if (!transforms) return undefined
        // Always recompute: the dirty flag may already be consumed by the time
        // the drawer reads the transform, and a stale cached identity hides
        // updated transforms entirely (focus-scale never reached concat44).
        transforms.clearCache()
        transforms.compose(this.boxWidth.toFloat(), this.boxHeight.toFloat())
        return transforms
    }

    sendVisibleAreaChanged(): void {
        const onVisibleAreaChange = this.style.onVisibleAreaChange
        if (onVisibleAreaChange !== undefined && (
            this.prevVisibleHeight !== this.visibleHeight ||
            this.prevVisibleWidth !== this.visibleWidth ||
            this.prevVisibleX !== this.visibleX ||
            this.prevVisibleY !== this.visibleY
        )) {
            let event = new ComponentVisibleAreaChangedEvent()
            event.x = this.visibleX
            event.y = this.visibleY
            event.width = this.visibleWidth
            event.height = this.visibleHeight
            event.prevX = this.prevVisibleX
            event.prevY = this.prevVisibleY
            event.prevWidth = this.prevVisibleWidth
            event.prevHeight = this.prevVisibleHeight
            event.componentX = this.globalX.toInt()
            event.componentY = this.globalY.toInt()
            event.fullWidth =  this.boxWidth.toInt()
            event.fullHeight = this.boxHeight.toInt()
            // @SuppressWarnings("redundant-non-null-assertion")
            onVisibleAreaChange!(event)
        }
    }

    sendOnBoundsChanged(): void {
        const moved = this.prevGlobalX != this.globalX || this.prevGlobalY != this.globalY
        const resized = this.prevWidth != this.boxWidth || this.prevHeight != this.boxHeight
        if (moved || resized) {
            const onBoundsChange = this.style.onBoundsChange
            const onMove = !moved ? undefined : this.style.onMove
            const onResize = !resized ? undefined : this.style.onResize
            if (onBoundsChange || onMove || onResize) {
                const event = new ComponentBoundsChangedEvent(
                    !moved ? ComponentEventType.Resized : !resized ? ComponentEventType.Moved : ComponentEventType.BoundsChanged,
                    this.boxWidth,
                    this.boxHeight,
                    this.localX,
                    this.localY,
                    this.globalX,
                    this.globalY,
                    this.prevWidth,
                    this.prevHeight,
                    this.prevLocalX,
                    this.prevLocalY,
                    this.prevGlobalX,
                    this.prevGlobalY,
                    getTimestamp()
                )
                scheduleCallback(() => {
                    onBoundsChange?.(event)
                    onMove?.(event)
                    onResize?.(event)
                })
            }
            this.prevLocalX = this.localX
            this.prevLocalY = this.localY
            this.prevGlobalX = this.globalX
            this.prevGlobalY = this.globalY
            this.prevWidth = this.boxWidth
            this.prevHeight = this.boxHeight
        }
    }

    get geometryDirty(): boolean {
        return this.isFlagSet(ComponentFlag.DirtyGeometry) || this.isFlagSet(ComponentFlag.ScrollDirty)
    }

    get fxDirty(): boolean {
        return this.isFlagSet(ComponentFlag.DirtyFX)
    }

    get dirty(): boolean {
        return this.isFlagSet(ComponentFlag.Dirty)
    }

    get scrollDirty(): boolean {
        return this.isFlagSet(ComponentFlag.ScrollDirty)
    }

    /**
     * Returns true if `DirtyGeometry` flag is explicitly set,
     * indicating an actual size/content geometry change (not just scroll repositioning).
     * Used by `BoxLayout.measureChild` to skip measurement for scroll-only dirty subtrees.
     */
    get hasGeometrySizeChange(): boolean {
        return this.isFlagSet(ComponentFlag.DirtyGeometry)
    }

    public get width(): float {
        return this.boxWidth
    }
    public set width(value: float) {
        if (this.boxWidth != value) {
            this.style.width = value
        }
    }

    public get height(): float {
        return this.boxHeight
    }
    public set height(value: float) {
        if (this.boxHeight != value) {
            this.style.height = value
        }
    }

    public get x(): float {
        return this.style.x.toFloat()
    }
    public set x(value: float) {
        this.style.x = value
    }

    public get y(): float {
        return this.style.y.toFloat()
    }
    public set y(value: float) {
        this.style.y = value
    }

    public get foreground(): Color {
        for (let node: ComponentNode | undefined = this; node; node = node?.parentComponent) {
            const foreground = node?.style.foreground
            if (foreground) return foreground
        }
        return Color.Black
    }

    get parentComponent(): ComponentNode | undefined {
        const result = super.parent
        if (result) return result as ComponentNode
        return result
    }

    protected onChildChanged(node: IncrementalNode): void {
        if (node.isKind(ComponentType.ComponentNode)) {
            this.setFlag(ComponentFlag.DirtyGeometry | ComponentFlag.DirtyHierarchy | ComponentFlag.DirtyEventHints)
            DamageTracker.current().add(this)
            // @SuppressWarnings("implicit-truthiness")
            if (this.cachedComponents && !node.isKind(ComponentType.LayeredPaneNode) && !node.isKind(ComponentType.WindowNode)) {
                this.cachedComponents = this.cachedComponentsZSorted = undefined
            }
            SemanticsDirtyTracker.current().markDirty()
        }
        else if (node.isKind(ComponentType.LayoutNode)) this.invalidateLayout()
        else if (node.isKind(ComponentType.PartialStyleNode)) {
            this.invalidateStyle()
            // A style node appearing or leaving the hierarchy can toggle
            // onClick or clippable — semantic-tree inputs.
            SemanticsDirtyTracker.current().markDirty()
        }
        else if (node.isKind(ComponentType.ComponentInfoNode)) {
            // Info node attached/detached (e.g. conditional UseSemantics) —
            // the ComponentInfo payload of this component changed.
            SemanticsDirtyTracker.current().markDirty()
        }
    }

    protected onComponentsChanged(components: ReadonlyArray<ComponentNode>): void {
    }

    public childrenHitBoxContains(eventX: int, eventY: int, parentX: int = 0, parentY: int = 0): boolean {
        const adjustedX = eventX - parentX
        const adjustedY = eventY - parentY
        const result = adjustedX >= this.childrenHitBoxLeft && adjustedX <= this.childrenHitBoxRight
            && adjustedY >= this.childrenHitBoxTop && adjustedY <= this.childrenHitBoxBottom
        return result
    }

    public responseAreaContains(eventX: float, eventY: float, parentX: float = 0, parentY: float = 0): boolean {
        if (this.componentResponseArea === undefined) {
            const localX = (eventX - this.globalX).toFloat()
            const localY = (eventY - this.globalY).toFloat()
            const result = 0 <= localX && localX <= this.boxWidth
                && 0 <= localY && localY <= this.boxHeight
            return result
        } else {
            const adjustedX = eventX - parentX
            const adjustedY = eventY - parentY
            for (const hitBox of this.componentResponseArea!) {
                if (adjustedX >= hitBox[0] && adjustedX <= hitBox[2]
                    && adjustedY >= hitBox[1] && adjustedY <= hitBox[3]) {
                    return true
                }
            }
            return false
        }
    }

    public get childrenHitBoxEmpty(): boolean {
        return this.childrenHitBoxLeft >= this.childrenHitBoxRight
            || this.childrenHitBoxTop >= this.childrenHitBoxBottom
    }

    public childrenHitBoxIntersectsWith(rect: Rect): boolean {
        const parent = this.parentComponent
        const x = parent ? parent.globalX : 0.0f
        let intersectionL = Math.max(x + this.childrenHitBoxLeft.toFloat(), rect.left)
        let intersectionR = Math.min(x + this.childrenHitBoxRight.toFloat(), rect.right)
        if (intersectionR <= intersectionL) return false

        const y = parent ? parent.globalY : 0.0f
        let intersectionT = Math.max(y + this.childrenHitBoxTop.toFloat(), rect.top)
        let intersectionB = Math.min(y + this.childrenHitBoxBottom.toFloat(), rect.bottom)
        if (intersectionB <= intersectionT) return false

        return true
    }

    updateGlobals(x: float, y: float): void {
        const parent = this.parentComponent
        const prevX = this.globalX
        const prevY = this.globalY
        if (parent) this.setGlobalPosition(
            x + this.localX,
            y + this.localY
        )
        // Descend only when this subtree moved or is geometry-dirty. A clean subtree's
        // global positions are already correct from the previous frame, so skipping it
        // avoids the per-frame full-tree walk (mirrors updateHitBox's short-circuit).
        if (this.geometryDirty || !similar(prevX, this.globalX) || !similar(prevY, this.globalY)) {
            const components = this.components
            const nChildren = components.length
            for (let i = 0; i < nChildren; i++) {
                components[i].updateGlobals(this.globalX, this.globalY)
            }
        }
    }

    updateHitBox(x: float, y: float): void {
        // TODO TBD should we include stroke in hit box?
        // initial component hitBox
        let left = this.globalX
        let top = this.globalY
        let right = left + this.boxWidth
        let bottom = top + this.boxHeight

        // compute component response area and change initial component hitBox if needed
        if (this.style.responseArea !== undefined) {
            this.componentResponseArea = []
            const regions = this.style.responseArea!.regions
            for (let i = 0; i < regions.length; i++) {
                const region = regions[i]
                const hitBox = region.computeRegion(this.globalX.toFloat(), this.globalY.toFloat(), (this.globalX + this.boxWidth).toFloat(), (this.globalY + this.boxHeight).toFloat())
                this.componentResponseArea!.push(new Float32Array([
                    hitBox[0] - x,
                    hitBox[1] - y,
                    hitBox[2] - x,
                    hitBox[3] - y
                ]))

                if (i == 0) {
                    left = hitBox[0].toFloat()
                    top = hitBox[1].toFloat()
                    right = hitBox[2].toFloat()
                    bottom = hitBox[3].toFloat()
                } else {
                    left = Math.min(left, hitBox[0]).toFloat()
                    top = Math.min(top, hitBox[1]).toFloat()
                    right = Math.max(right, hitBox[2]).toFloat()
                    bottom = Math.max(bottom, hitBox[3]).toFloat()
                }
            }
        }

        // compute hitBox for current node and all it's descendants
        const components = this.components
        const nChildren = components.length
        const clip = this.style.clippable
        const dirty = this.geometryDirty
        for (let i = 0; i < nChildren; i++) {
            let child = components[i]
            if (dirty) child.updateHitBox(this.globalX, this.globalY)
            if (!clip) {
                left = Math.min(left, child.childrenHitBoxLeft.toFloat() + this.globalX).toFloat()
                top = Math.min(top, child.childrenHitBoxTop.toFloat() + this.globalY).toFloat()
                right = Math.max(right, child.childrenHitBoxRight.toFloat() + this.globalX).toFloat()
                bottom = Math.max(bottom, child.childrenHitBoxBottom.toFloat() + this.globalY).toFloat()
            }
        }

        // Handle hitBox
        this.childrenHitBoxLeft = (left - x).toInt()
        this.childrenHitBoxRight = (right - x).toInt()
        this.childrenHitBoxTop = (top - y).toInt()
        this.childrenHitBoxBottom = (bottom - y).toInt()
    }

    // Measurable
    get children(): ReadonlyArray<MeasurableChild> { return this.components }
    get widthPolicy(): SizePolicy { return this.style.widthPolicy }
    get heightPolicy(): SizePolicy { return this.style.heightPolicy }
    get preliminaryWidth(): float { return this.boxWidth }
    get preliminaryHeight(): float { return this.boxHeight }
    setSize(width: float, height: float): void {
        setNodeSizeAsIs(this, width, height)
    }

    // Placeable
    place(x: float, y: float): void {
        this.x = x
        this.y = y
    }

    closeResource(): void {
        this.drawer.clean()
    }

    override dispose(): void {
        super.dispose()
        DamageTracker.current().remove(this)
        this.closeResource()
        const onDispose = this.computedStyle.onDispose
        if (onDispose) {
            scheduleCallback(() => { onDispose(new ComponentEvent(ComponentEventType.Disposed, getTimestamp())) })
        }
    }

    override incrementalUpdateDone(parent?: IncrementalNode): void {
        super.incrementalUpdateDone(parent)
        this.revalidateStyle()
        if (this.isFlagSet(ComponentFlag.DirtyEventHints)) {
            let flags: int = this.style.onVisibleAreaChange ? ComponentFlag.HasVisibleAreaListeners : 0
            if (this.style.onBoundsChange || this.style.onMove || this.style.onResize) {
                flags |= ComponentFlag.HasBoundsListeners
            }
            for (let child = this.firstChild; child; child = child?.nextSibling) {
                // @SuppressWarnings("redundant-non-null-assertion")
                if (child!.isKind(ComponentType.LayeredPaneNode)) flags |= ComponentFlag.HasDescendantLayers | ComponentFlag.HasChildLayers
                // @SuppressWarnings("redundant-non-null-assertion")
                if (child!.isKind(ComponentType.ComponentNode)) {
                    const node = child as ComponentNode
                    if (node.hasVisibleAreaListeners) flags |= ComponentFlag.HasVisibleAreaListeners
                    if (node.hasBoundsListeners) flags |= ComponentFlag.HasBoundsListeners
                    if (node.hasDescendantLayers) flags |= ComponentFlag.HasDescendantLayers
                    if (flags == ComponentFlag.AllEventHints) break
                }
            }
            this.cleanFlag(ComponentFlag.AllEventHints)
            this.setFlag(flags)
        }
        this.parentComponent?.setFlag(this._flags & ComponentFlag.PropagateToParent)
        this.cleanFlag(ComponentFlag.DirtyHierarchy | ComponentFlag.DirtyEventHints)
    }

    invalidateStyle(): void {
        this.setFlag(ComponentFlag.InvalidStyle)
    }

    invalidateLayout(): void {
        this.isLayoutValid = false
        this.setFlag(ComponentFlag.DirtyGeometry)
        DamageTracker.current().add(this)
    }

    revalidateStyle(): void {
        if (this.isFlagSet(ComponentFlag.InvalidStyle)) {
            this.cleanFlag(ComponentFlag.InvalidStyle)
            let all: Style | undefined = undefined // created only if there is several partial styles
            let last: Style | undefined = undefined
            for (let child = this.firstChild; child; child = child?.nextSibling) {
                // @SuppressWarnings("redundant-non-null-assertion")
                const partial = DataNode.extract<Style>(ComponentType.PartialStyleNode, child!)
                // @SuppressWarnings("implicit-truthiness")
                if (partial) {
                    // @SuppressWarnings("implicit-truthiness")
                    if (last) {
                        // @SuppressWarnings("implicit-truthiness")
                        if (!all) {
                            all = {}
                            appendDefinedStyle(all, last)
                        }
                        appendDefinedStyle(all, partial)
                    }
                    last = partial
                }
            }
            const mergedStyle = all ?? last
            const previousZIndex = this.computedStyle.zIndex
            this.computedStyle.assignStyle(mergedStyle)
            if (this.computedStyle.zIndex !== previousZIndex) {
                this.parentComponent?.invalidateComponentsOrder()
            }
            // Differentiate FX-only vs geometry changes to avoid unnecessary layout remeasurement.
            // Layout-affecting properties: size, padding, margin, position, visibility, flow weight, z-index.
            if (hasLayoutChange(mergedStyle)) {
                this.setFlag(ComponentFlag.DirtyGeometry)
            }
            this.setFlag(ComponentFlag.DirtyFX)
            this.setFlag(ComponentFlag.DirtyEventHints) // TODO try to not invalidate it on each style change
            DamageTracker.current().add(this)
            // Check if the component is eligible for receiving pointer events.
            this.hasPointerEventHandlers = !!this.style.focusable // TODO this should be removed after proper focus implemented
                || !!this.style.onClick || !!this.style.onDoubleClick || !!this.style.onPointerLongPress
                || !!this.style.onPointerDown || !!this.style.onPointerUp || !!this.style.onPointerMove
                || !!this.style.onPointerEnter || !!this.style.onPointerLeave || !!this.style.onPointerDrag
                || !!this.style.onDrop || !!this.style.onDragEnter || !!this.style.onDragLeave
                || !!this.style.onPointerScroll || !!this.style.dragData
                || !!this.style.onMultiPointerDown || !!this.style.onMultiPointerUp || !!this.style.onMultiPointerMove
        }
    }

    private isFlagSet(flag: int): boolean {
        return (this._flags & flag) != 0
    }

    private applyFlag(flag: int, set: boolean): void {
        this._flags = set ? (this._flags | flag) : (this._flags & ~flag)
    }

    private setFlag(flag: int): void {
        this._flags |= flag
    }

    private cleanFlag(flag: int): void {
        this._flags &= ~flag
    }

    get hierarchyDirty(): boolean {
        return this.isFlagSet(ComponentFlag.DirtyHierarchy)
    }

    set hierarchyDirty(dirty: boolean) {
        this.applyFlag(ComponentFlag.DirtyHierarchy, dirty)
    }

    get hasVisibleAreaListeners(): boolean {
        return this.isFlagSet(ComponentFlag.HasVisibleAreaListeners)
    }

    get hasBoundsListeners(): boolean {
        return this.isFlagSet(ComponentFlag.HasBoundsListeners)
    }

    get hasDescendantLayers(): boolean {
        return this.isFlagSet(ComponentFlag.HasDescendantLayers)
    }

    get hasChildLayers(): boolean {
        return this.isFlagSet(ComponentFlag.HasChildLayers)
    }

    /**
     * The layout that measures and positions this node.
     *
     * Taken from the `LayoutNode` data child that [UseLayout] attaches,
     * and [Layouts.Free] when the node has none.
     * The scan is cached until [invalidateLayout] marks the result stale,
     * which happens when such a child appears, leaves, or changes its layout.
     * A node that never had one therefore never scans its children at all.
     */
    get layout(): Layout {
        if (!this.isLayoutValid) {
            this.cachedLayout = Layouts.Free
            for (let child = this.firstChild; child; child = child?.nextSibling) {
                // @SuppressWarnings("redundant-non-null-assertion")
                const layout = DataNode.extract<Layout>(ComponentType.LayoutNode, child!)
                // @SuppressWarnings("implicit-truthiness")
                if (layout) this.cachedLayout = layout
            }
            this.isLayoutValid = true
        }
        return this.cachedLayout
    }

    markGeometryDirty(): void {
        this.setFlag(ComponentFlag.DirtyGeometry)
        DamageTracker.current().add(this)
    }

    markFxDirty(): void {
        this.setFlag(ComponentFlag.DirtyFX)
        DamageTracker.current().add(this)
    }

    /**
     * Marks this node and all ancestors as needing layout repositioning
     * due to scroll offset change only (no size/content change).
     * Sets `ScrollDirty` flag which triggers layout but skips measurement.
     */
    markScrollDirty(): void {
        // Walk up the ancestor chain: the layout pass descends from the root
        // gated on geometryDirty (updateGlobals/updateHitBox skip clean
        // subtrees), so a scroll-dirty node is only re-laid-out when every
        // ancestor up to the root is dirty too. Marking just `this` left the
        // node unreachable — the content froze and the scrollbar thumb
        // stopped tracking.
        let node: IncrementalNode | undefined = this
        while (node) {
            if (node instanceof ComponentNode) {
                if (node.scrollDirty) break
                node.setFlag(ComponentFlag.ScrollDirty)
            }
            node = node?.parent
        }
        DamageTracker.current().add(this)
        SemanticsDirtyTracker.current().markDirty()
    }

    markGeometryClean(): void {
        this.cleanFlag(ComponentFlag.DirtyGeometry)
    }

    markFxClean(): void {
        this.cleanFlag(ComponentFlag.DirtyFX)
    }

    markClean(): void {
        this.cleanFlag(ComponentFlag.Dirty)
    }

    requestRedraw(): void {
        this.markGeometryDirty()
    }

    /**
     * Captures the constraints offered to this node for change detection on the
     * next measure pass. Constraints are immutable, so the reference is stored
     * directly; the comparison reads values via [Constraints.similarTo].
     */
    recordLastConstraints(constraints: Constraints): void {
        this.lastConstraints = constraints
    }

    /**
     * Debug-only description of this node's layout violations. Self-checks
     * (constraint) live here; child-relation checks (out-of-bounds, overlap)
     * are delegated to the node's layout, and subclasses add their own.
     */
    debugDescribeLayoutViolations(): Array<LayoutViolation> {
        const violations = new Array<LayoutViolation>()
        if (!this.style.visible) return violations
        this.describeConstraintViolation(violations)
        this.layout.debugDescribeChildViolations(this, violations)
        return violations
    }

    private describeConstraintViolation(out: Array<LayoutViolation>): void {
        const constraints = this.lastConstraints
        if (constraints == undefined) return
        const offeredWidth = constraints.maxWidth
        const offeredHeight = constraints.maxHeight
        const excessWidth = isFinite(offeredWidth) ? this.boxWidth - offeredWidth : 0.0
        const excessHeight = isFinite(offeredHeight) ? this.boxHeight - offeredHeight : 0.0
        if (excessWidth <= BOUNDS_TOLERANCE && excessHeight <= BOUNDS_TOLERANCE) return

        let excess = ""
        if (excessWidth > BOUNDS_TOLERANCE) {
            excess += ` width ${Math.round(this.boxWidth)} > ${Math.round(offeredWidth)}`
        }
        if (excessHeight > BOUNDS_TOLERANCE) {
            excess += ` height ${Math.round(this.boxHeight)} > ${Math.round(offeredHeight)}`
        }
        let parentDescription = "unknown"
        const parent = this.parentComponent
        if (parent !== undefined) parentDescription = describeNode(parent)
        out.push(new ConstraintViolation(this.id,
            `node ${describeNode(this)} exceeds the constraints offered by its parent ` +
            `${parentDescription}:${excess}`))
    }

    debugInfo(): Map<string, string> | undefined {
        return undefined
    }
}

/**
 * Checks if the given style contains layout-affecting properties that require
 * geometry remeasurement. Visual-only changes (color, filters, shadows, etc.)
 * should NOT trigger a full layout pass.
 */
function hasLayoutChange(style?: Style): boolean {
    // @SuppressWarnings("implicit-truthiness")
    if (!style) return false
    return style.width !== undefined || style.height !== undefined
        || style.size !== undefined
        || style.minWidth !== undefined || style.minHeight !== undefined
        || style.maxWidth !== undefined || style.maxHeight !== undefined
        || style.minSize !== undefined || style.maxSize !== undefined
        || style.widthSpec !== undefined || style.heightSpec !== undefined
        || style.widthPolicy !== undefined || style.heightPolicy !== undefined
        || style.sizePolicy !== undefined
        || style.padding !== undefined || style.margin !== undefined
        || style.x !== undefined || style.y !== undefined
        || style.position !== undefined
        || style.alignment !== undefined
        || style.verticalAlignment !== undefined || style.horizontalAlignment !== undefined
        || style.flowWeight !== undefined
        || style.visible !== undefined
        || style.sticky !== undefined
        || style.rtl !== undefined
        || style.zIndex !== undefined || style.zOrder !== undefined
}

class ComponentFlag {
    static readonly DirtyGeometry: int = 1 << 0
    static readonly DirtyFX: int = 1 << 1
    static readonly ScrollDirty: int = 1 << 9
    static readonly Dirty: int = ComponentFlag.DirtyFX | ComponentFlag.DirtyGeometry | ComponentFlag.ScrollDirty
    static readonly DirtyHierarchy: int = 1 << 2
    static readonly DirtyEventHints: int = 1 << 3
    static readonly HasVisibleAreaListeners: int = 1 << 4
    static readonly HasBoundsListeners: int = 1 << 5
    static readonly HasDescendantLayers: int = 1 << 6
    static readonly HasChildLayers: int = 1 << 7
    static readonly InvalidStyle: int = 1 << 8
    static readonly AllEventHints: int = ComponentFlag.HasVisibleAreaListeners | ComponentFlag.HasBoundsListeners | ComponentFlag.HasDescendantLayers | ComponentFlag.HasChildLayers
    static readonly PropagateToParent: int = ComponentFlag.DirtyFX | ComponentFlag.DirtyGeometry | ComponentFlag.DirtyHierarchy | ComponentFlag.DirtyEventHints | ComponentFlag.ScrollDirty
}

/**
 * Specifies how to handle the focus event in the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnFocus(listener: (event: ComponentEvent) => void): void {
    const parent = ComponentNode.byContext('OnFocus')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onFocus: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do after adding the contextual component to a composition.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnAppear(listener: (event: ComponentEvent) => void): void {
    const parent = ComponentNode.byContext('OnAppear')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onAppear: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do after removing the contextual component from a composition.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnDispose(listener: (event: ComponentEvent) => void): void {
    const parent = ComponentNode.byContext('OnDispose')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onDispose: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when the contextual component is resized.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnResize(listener: (event: ComponentBoundsChangedEvent) => void): void {
    const parent = ComponentNode.byContext('OnResize')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onResize: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when the contextual component is moved.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnMove(listener: (event: ComponentBoundsChangedEvent) => void): void {
    const parent = ComponentNode.byContext('OnMove')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onMove: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when changing the bounds of the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnBoundsChange(listener: (event: ComponentBoundsChangedEvent) => void): void {
    const parent = ComponentNode.byContext('OnBoundsChange')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onBoundsChange: listener }, () => parent.invalidateStyle())
}

/**
 * Fires when visible are of a n element changed by scrolling or clipping or resize
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnVisibleAreaChange(listener: (event: ComponentVisibleAreaChangedEvent) => void): void {
    const parent = ComponentNode.byContext('OnVisibleAreaChange')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onVisibleAreaChange: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies how to handle key press by the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnKeyDown(listener: (event: KeyboardEvent) => void): void {
    const parent = ComponentNode.byContext('OnKeyDown')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onKeyDown: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies how to handle text input in the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnTextInput(listener: (event: TextInputEvent) => void): void {
    const parent = ComponentNode.byContext('OnTextInput')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onTextInput: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies how to handle key release by the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnKeyUp(listener: (event: KeyboardEvent) => void): void {
    const parent = ComponentNode.byContext('OnKeyUp')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onKeyUp: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when someone stops pressing the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnPointerUp(listener: (event: PointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnPointerUp')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onPointerUp: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when someone starts pressing the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnPointerDown(listener: (event: PointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnPointerDown')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onPointerDown: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when someone taps the contextual component twice.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnDoubleClick(listener: (event: PointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnDoubleClick')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onDoubleClick: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when someone taps the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnClick(listener: (event: PointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnClick')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onClick: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when someone presses the contextual component for a while.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnPointerLongPress(listener: (event: PointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnPointerLongPress')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onPointerLongPress: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when the pointer moves within the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnPointerMove(listener: (event: PointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnPointerMove')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onPointerMove: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies how to handle the drag event in the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnPointerDrag(listener: (event: PointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnPointerDrag')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onPointerDrag: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when the pointer enters the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnPointerEnter(listener: (event: PointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnPointerEnter')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onPointerEnter: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when the pointer leaves the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnPointerLeave(listener: (event: PointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnPointerLeave')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onPointerLeave: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when the dragged element enters the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnDragEnter(listener: (event: PointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnDragEnter')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onDragEnter: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when the dragged element leaves the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnDragLeave(listener: (event: PointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnDragLeave')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onDragLeave: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies how to handle the scroll event in the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnPointerScroll(listener: (event: PointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnPointerScroll')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onPointerScroll: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies how to handle the drop event in the contextual component.
 * @param listener - event handler that will be called when it occurs, receives PointerEvent and optional DropData
 */
@memo
export function OnDrop(listener: (event: PointerEvent, data: DropData<object> | undefined) => void): void {
    const parent: ComponentNode = ComponentNode.byContext('OnDrop')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onDrop: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when someone starts pressing the contextual component in few points.
 * Called each time a new pointer is detected.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnMultiPointerDown(listener: (multiEvent: MultiPointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnMultiPointerDown')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onMultiPointerDown: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when someone stops pressing the contextual component in few points.
 * Called each time one of pointers leaves.
 * @param listener - event handler that will be called when it occurs
*/
@memo
export function OnMultiPointerUp(listener: (multiEvent: MultiPointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnMultiPointerUp')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onMultiPointerUp: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when the pointer moves within the contextual component in few points.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnMultiPointerMove(listener: (multiEvent: MultiPointerEvent) => void): void {
    const parent = ComponentNode.byContext('OnMultiPointerMove')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, { onMultiPointerMove: listener }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when someone starts pinching within the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnPinch(pinchInfo: PinchInfo, listener: (gesture: PointerEventWithGesture<PinchGesture>) => void): void {
    const filter = new PinchGestureFilter(pinchInfo)
    const parent = ComponentNode.byContext('OnPinch')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, {
        onPinchGesture: (event) => {
            if (filter.check(event.gesture)) {
                listener(event)
            }
        }
    }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when someone starts rotating within the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnRotate(rotateInfo: RotateInfo, listener: (gesture: PointerEventWithGesture<RotateGesture>) => void): void {
    const filter = new RotateGestureFilter(rotateInfo)
    const parent = ComponentNode.byContext('OnRotate')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, {
        onRotateGesture: (event) => {
            if (filter.check(event.gesture)) {
                listener(event)
            }
        }
    }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when someone starts translating within the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnTranslate(shiftInfo: ShiftInfo, listener: (gesture: PointerEventWithGesture<TranslateGesture>) => void): void {
    const filter = new TranslateGestureFilter(shiftInfo)
    const parent = ComponentNode.byContext('OnTranslate')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, {
        onTranslateGesture: (event) => {
            if (filter.check(event.gesture)) {
                listener(event)
            }
        }
    }, () => parent.invalidateStyle())
}

/**
 * Specifies what to do when someone starts swiping within the contextual component.
 * @param listener - event handler that will be called when it occurs
 */
@memo
export function OnSwipe(swipeInfo: SwipeInfo, listener: (gesture: PointerEventWithGesture<SwipeGesture>) => void): void {
    const filter = new SwipeGestureFilter(swipeInfo)
    const parent = ComponentNode.byContext('OnSwipe')
    DataNode.attach<Style>(ComponentType.PartialStyleNode, {
        onSwipeGesture: (event) => {
            if (filter.check(event.gesture)) {
                listener(event)
            }
        }
    }, () => parent.invalidateStyle())
}

/**
 * @returns a state that tracks whether the component is hovered over or not
 */
@memo
export function rememberHoveredState(): ReadableState<boolean> {
    const hovered = rememberMutableState(false)
    UseStyle({
        hoverable: true,
        onPointerEnter: () => { hovered.value = true },
        onPointerLeave: () => { hovered.value = false },
    })
    return hovered
}

/**
 * Declarative haptic feedback for the contextual component.
 *
 * Stores the haptic scene in the component's style, so that components
 * (Button, ToggleButton, Slider, etc.) can auto-trigger haptic feedback
 * on their primary interaction without requiring an imperative
 * `ambientHapticCenter()?.trigger()` call in every handler.
 *
 * Usage inside a component body:
 *   Component(ThemeStyle('Button')) {
 *       UseHapticFeedback(HapticScene.TAP_PRIMARY)
 *       // ... child content ...
 *   }
 *
 * Or as a style property:
 *   Component({ hapticFeedback: HapticScene.TAP_PRIMARY, onClick: handler }) {
 *       // ...
 *   }
 */
@memo
export function UseHapticFeedback(scene: HapticScene): void {
    const parent = ComponentNode.byContext('UseHapticFeedback')
    DataNode.attach<Style>(ComponentType.PartialStyleNode,
        { hapticFeedback: scene },
        () => parent.invalidateStyle())
}
