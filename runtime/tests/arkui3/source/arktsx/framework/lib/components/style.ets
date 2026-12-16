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

import { parseNumber } from '../utils'
import {
    Color,
} from "../graphics/color"
import { VisualTransforms } from "../graphics/transforms"
import { ComputableState } from "arkui.incremental.runtime"
import { ComponentNode } from "./component"

import {
    ResponseArea
} from "../graphics/responseArea"

import {
    Indents,
} from "../layout/indents"

import { Position } from '../layout/position'
import { Size } from '../layout/size'
import { SizePolicy } from '../layout/policy'

import {
    Alignment,
    HorizontalAlignment,
    horizontalAlignment,
    VerticalAlignment,
    verticalAlignment,
} from "../layout/alignment"
import {
    RoundedCorners
} from "../graphics/corners"

import {
    Cursor,
    Consumable,
    Data,
    KeyboardEvent,
    PointerEvent,
    TextInputEvent,
    MultiPointerEvent,
} from "arktsx.graphics"
import {
    GestureOrEvent,
    PointerEventWithGesture,
    PinchGesture,
    RotateGesture,
    TranslateGesture,
    SwipeGesture
} from "../gestures"
import { Stroke } from "../graphics/stroke"
import { Shadow } from "../graphics/shadow"
import { Gradient } from "../graphics/gradient"
import { VisualFilters, filters as makeFilters } from "../graphics/filters"
import { DropData } from "../gestures"
import { HttpClient } from "arktsx.http-client"
import { Dispatcher } from "arktsx.io"
import { ApplicationControl } from "../window/application"
import { PersistentStorage, ResourceManager } from "../utils"
import { endsWith } from "../utils/tools"
import { HapticCenter } from "../haptics/hapticCenter"
import { HapticScene } from "../haptics/hapticScene"

type Listener<Event> = (event: Event) => void
type Listener2<First, Second> = (f: First, s: Second) => void

export type GraspMessageListener = (data: jsonx.JsonElement) => jsonx.JsonElement | undefined

/*
The application context passed to your app's entry function.

Provides access to system services: clipboard, HTTP client, persistent
storage, resource manager, dispatcher, and application lifecycle control.

Received as the parameter to [ApplicationEntry] (or the `ui` callback
passed to [RunApplication]).

See also: [ApplicationEntry], [RunApplication], [ApplicationOptions]
*/
export interface ApplicationContext {
    /**
     * Canonical application name used for storage paths and platform-specific directories.
     */
    readonly appName: string
    /**
     * Returns the interface to control the application at runtime.
     * It provides access to frame capture, input injection,
     * clipboard, messaging, and lifecycle operations.
     */
    getApplicationControl(): ApplicationControl

    getHttpClient(): HttpClient
    getDispatcher(): Dispatcher
    getPersistentStorage(): PersistentStorage
    getResourceManager(): ResourceManager
    getHapticCenter(): HapticCenter | undefined
    /**
     * Update the application/system font scale (accessibility text-size
     * multiplier) at runtime. Texts measured after the call use the new scale;
     * already-measured texts re-resolve it on their next style/text-option
     * invalidation.
     */
    setApplicationFontScale(scale: number): void
    copyToClipboard(text: string): Promise<void>
    copyImageToClipboard(data: Data): Promise<void>
    getClipboardText(): Promise<string>
    getServiceUrl(): string|undefined
    /**
     * The root of the component tree this app is rendering, once the window has
     * resolved it. An app that inspects its own screen — a self-check, a QA
     * pass, a dump — starts here, and needs no external viewer to do it.
     */
    getRootNode(): ComputableState<ComponentNode> | undefined
    requestExit(): void
    addGraspMessageListener(listener: GraspMessageListener): void
    removeGraspMessageListener(listener: GraspMessageListener): void
}

export class ComponentEvent extends Consumable {
    context?: ApplicationContext
    type: ComponentEventType = ComponentEventType.Unknown
    timestamp: long = 0
    constructor(type: ComponentEventType, timestamp: long, context?: ApplicationContext) {
        super()
        this.type = type
        this.timestamp = timestamp
        this.context = context
    }
}

export class ComponentBoundsChangedEvent extends ComponentEvent {
    readonly width: number
    readonly height: number
    readonly localX: number
    readonly localY: number
    readonly globalX: number
    readonly globalY: number

    readonly prevWidth: number
    readonly prevHeight: number
    readonly prevLocalX: number
    readonly prevLocalY: number
    readonly prevGlobalX: number
    readonly prevGlobalY: number

    constructor(
        type: ComponentEventType,
        width: number,
        height: number,
        localX: number,
        localY: number,
        globalX: number,
        globalY: number,
        prevWidth: number,
        prevHeight: number,
        prevLocalX: number,
        prevLocalY: number,
        prevGlobalX: number,
        prevGlobalY: number,
        timestamp: long,
        context?: ApplicationContext
    ) {
        super(type, timestamp, context)
        this.width = width
        this.height = height
        this.localX = localX
        this.localY = localY
        this.globalX = globalX
        this.globalY = globalY
        this.prevWidth = prevWidth
        this.prevHeight = prevHeight
        this.prevLocalX = prevLocalX
        this.prevLocalY = prevLocalY
        this.prevGlobalX = prevGlobalX
        this.prevGlobalY = prevGlobalY
    }
}

export class ComponentVisibleAreaChangedEvent {
    /** Current visible area width */
    public width: int = 0
    /** Current visible area height */
    public height: int = 0
    /** Current visible area x coordinate */
    public x: int = 0
    /** Current visible area y coordinate */
    public y: int = 0
    /** Current component width */
    public fullWidth: int = 0
    /** Current component height */
    public fullHeight: int = 0
    /** Current component x coordinate */
    public componentX: int = 0
    /** Current component y coordinate */
    public componentY: int = 0
    /** Previous visible area width */
    public prevWidth: int = 0
    /** Previous visible area height */
    public prevHeight: int = 0
    /** Previous visible area x coordinate */
    public prevX: int = 0
    /** Previous visible area y coordinate */
    public prevY: int = 0
}

export enum ComponentEventType {
    Appeared,
    Added,
    Disposed,
    Resized,
    Moved,
    BoundsChanged,
    FocusGet,
    FocusLost,
    Unknown,
}

/*
Universal style interface used by all components.

[H4] is the most-used type in the framework. Every component accepts
a subtype of it. Fields are organized into categories:

- **Look**: [backgroundColor], [color], [gradient], [stroke], [shadow],
  [corners], [foreground], [opacity], [filters], [transforms]
- **Geometry**: [width], [height], [size], [padding], [minSize],
  [maxSize], [position], [x], [y], [widthSpec], [heightSpec], [zOrder],
  [flowWeight]
- **Policy**: [visible], [hidden], [alignment], [sizePolicy],
  [widthPolicy], [heightPolicy]
- **Behavior**: [focusable], [hoverable], [clippable], [cursor],
  [responseArea]
- **Events**: [onClick], [onPointerDown], [onPointerUp],
  [onPointerEnter], [onPointerLeave], [onAppear], [onDispose],
  [onResize], [onBoundsChange], and gesture handlers

All fields are optional — unset fields fall back to component defaults
or theme values.

```ets
Container({
  width: 200, height: 100,
  backgroundColor: Color.White,
  corners: RoundedCorners.dp(8),
  stroke: stroke(1, Color.Gray),
  onClick: () => { handleTap() }
})
```

See also: [ButtonStyle], [TextStyle], [FlowStyle]
*/
export interface Style {
    // Look
    // @SuppressWarnings("optional-interface-property")
    backgroundColor?: Color

    // Geometry
    // @SuppressWarnings("optional-interface-property")
    size?: Size
    // @SuppressWarnings("optional-interface-property")
    width?: number
    // @SuppressWarnings("optional-interface-property")
    height?: number
    /** Padding is border-box: it consumes space inside [width] / [height]
        rather than increasing the component's outer dimensions. For a
        50x50 button with padding 20 on each side, the content area is
        10x10. Use [Indents.dp] or the [indents] helper to construct. */
    // @SuppressWarnings("optional-interface-property")
    padding?: Indents
    /** Space outside the component's border, pushing adjacent siblings away. */
    // @SuppressWarnings("optional-interface-property")
    margin?: Indents
    // @SuppressWarnings("optional-interface-property")
    minSize?: Size
    // @SuppressWarnings("optional-interface-property")
    minWidth?: number
    // @SuppressWarnings("optional-interface-property")
    minHeight?: number
    // @SuppressWarnings("optional-interface-property")
    maxSize?: Size
    // @SuppressWarnings("optional-interface-property")
    maxWidth?: number
    // @SuppressWarnings("optional-interface-property")
    maxHeight?: number
    // @SuppressWarnings("optional-interface-property")
    position?: Position
    // @SuppressWarnings("optional-interface-property")
    x?: number
    // @SuppressWarnings("optional-interface-property")
    y?: number
    // @SuppressWarnings("optional-interface-property")
    widthSpec?: string
    // @SuppressWarnings("optional-interface-property")
    heightSpec?: string
    /** Paint/hit-test z-order; higher renders on top. Alias of [zIndex]. */
    // @SuppressWarnings("optional-interface-property")
    zOrder?: int
    /** Relative share of the free main-axis space for Flow/Row/Column children
        with [SizePolicy.Stretched]. Missing or <= 0 counts as 1 (equal share). */
    // @SuppressWarnings("optional-interface-property")
    flowWeight?: number

    // Policy
    // @SuppressWarnings("optional-interface-property")
    visible?: boolean
    // @SuppressWarnings("optional-interface-property")
    alignment?: Alignment
    // @SuppressWarnings("optional-interface-property")
    horizontalAlignment?: HorizontalAlignment
    // @SuppressWarnings("optional-interface-property")
    verticalAlignment?: VerticalAlignment
    // @SuppressWarnings("optional-interface-property")
    rtl?: boolean
    // @SuppressWarnings("optional-interface-property")
    sizePolicy?: SizePolicy
    // @SuppressWarnings("optional-interface-property")
    widthPolicy?: SizePolicy
    // @SuppressWarnings("optional-interface-property")
    heightPolicy?: SizePolicy

    // Behavior
    // @SuppressWarnings("optional-interface-property")
    focusable?: boolean
    // @SuppressWarnings("optional-interface-property")
    hoverable?: boolean
    // @SuppressWarnings("optional-interface-property")
    clippable?: boolean
    // @SuppressWarnings("optional-interface-property")
    consumeEvents?: boolean
    // @SuppressWarnings("optional-interface-property")
    responseArea?: ResponseArea

    // @SuppressWarnings("optional-interface-property")
    cursor?: Cursor
    /** Haptic scene to fire on the component's primary action (click, toggle, etc.). */
    // @SuppressWarnings("optional-interface-property")
    hapticFeedback?: HapticScene

    // ComponentNotifications
    // @SuppressWarnings("optional-interface-property")
    onFocus?: (event: ComponentEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onAppear?: (event: ComponentEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onDispose?: (event: ComponentEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onMove?: (event: ComponentBoundsChangedEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onResize?: (event: ComponentBoundsChangedEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onBoundsChange?: (event: ComponentBoundsChangedEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onVisibleAreaChange?: (event: ComponentVisibleAreaChangedEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onKeyDown?: (event: KeyboardEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onKeyUp?: (event: KeyboardEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onTextInput?: (event: TextInputEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onPointerDown?: (event: PointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onPointerUp?: (event: PointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onPointerLongPress?: (event: PointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onClick?: (event: PointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onDoubleClick?: (event: PointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onPointerMove?: (event: PointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onPointerDrag?: (event: PointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onPointerEnter?: (event: PointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onPointerLeave?: (event: PointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onPointerScroll?: (event: PointerEvent) => void

    // @SuppressWarnings("optional-interface-property")
    onDragEnter?: (event: PointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onDragLeave?: (event: PointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onDrop?: (event: PointerEvent, data: DropData<object> | undefined) => void
    // @SuppressWarnings("optional-interface-property")
    dragData?: DropData<object>
    // @SuppressWarnings("optional-interface-property")
    onMultiPointerMove?: (multiEvent: MultiPointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onMultiPointerDown?: (multiEvent: MultiPointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    onMultiPointerUp?: (multiEvent: MultiPointerEvent) => void

    // @SuppressWarnings("optional-interface-property")
    onPinchGesture?: (event: PointerEventWithGesture<PinchGesture>) => void
    // @SuppressWarnings("optional-interface-property")
    onRotateGesture?: (event: PointerEventWithGesture<RotateGesture>) => void
    // @SuppressWarnings("optional-interface-property")
    onTranslateGesture?: (event: PointerEventWithGesture<TranslateGesture>) => void
    // @SuppressWarnings("optional-interface-property")
    onSwipeGesture?: (event: PointerEventWithGesture<SwipeGesture>) => void
    // @SuppressWarnings("optional-interface-property")
    onCustomGesture?: (event: PointerEvent) => void
    // @SuppressWarnings("optional-interface-property")
    beforeAnyPointerEvents? : (triggeredEvent: PointerEvent, events: GestureOrEvent[]) => void
    // todo: add more listeners for style changes
    // @SuppressWarnings("optional-interface-property")
    onStyleFocusableChanged?: (style: Style) => void

    // Own
    // @SuppressWarnings("optional-interface-property")
    innerStyles?: Map<string, Style>
    // @SuppressWarnings("optional-interface-property")
    color?: Color
    // @SuppressWarnings("optional-interface-property")
    filters?: VisualFilters
    // @SuppressWarnings("optional-interface-property")
    transforms?: VisualTransforms
    // @SuppressWarnings("optional-interface-property")
    foreground?: Color
    /** Alias for foreground. Use this for text color — it's forward-compatible if the name ever changes. */
    // @SuppressWarnings("optional-interface-property")
    textColor?: Color
    // @SuppressWarnings("optional-interface-property")
    gradient?: Gradient
    // @SuppressWarnings("optional-interface-property")
    corners?: RoundedCorners
    // @SuppressWarnings("optional-interface-property")
    stroke?: Stroke
    // @SuppressWarnings("optional-interface-property")
    shadow?: Shadow
    /** Opacity of the component, 0.0 (transparent) to 1.0 (opaque). Shorthand for filters().opacity(). */
    // @SuppressWarnings("optional-interface-property")
    opacity?: number
    /** Paint/hit-test z-order; higher renders on top. Alias of [zOrder]. */
    // @SuppressWarnings("optional-interface-property")
    zIndex?: int
    // @SuppressWarnings("optional-interface-property")
    sticky?: boolean
    // @SuppressWarnings("optional-interface-property")
    clipPath?: string
    //clipFactory?: ClipPathFactory
}

function joinFilters(source?: VisualFilters, target?: VisualFilters): VisualFilters | undefined {
    if (source === undefined || target === undefined) {
        return source
    }
    source.clearCache()
    source.colorFiltersInfo = source.colorFiltersInfo.concat(target.colorFiltersInfo)
    source.imageFiltersInfo = source.imageFiltersInfo.concat(target.imageFiltersInfo)

    return source
}

/**
 * Style updates replace the node's transforms: the incoming literal is the
 * node's full transform spec. The previous compose-with-previous semantics
 * accumulated stale transforms on every re-apply (scales multiplied,
 * rotations summed) and aliased the literal's mutable object into the node
 * style, so an updated scaleAt never took visual effect.
 */
function joinTransforms(source?: VisualTransforms): VisualTransforms | undefined {
    return source
}

export class ComponentStyle {
    visible: boolean = true
    sticky: boolean = false
    rtl: boolean = false

    verticalAlignment: VerticalAlignment = VerticalAlignment.Center
    horizontalAlignment: HorizontalAlignment = HorizontalAlignment.Center

    // Graphics
    color: Color = Color.Transparent
    foreground?: Color
    /** Alias for foreground. Use this for text color — it's forward-compatible if the name ever changes. */
    textColor?: Color
    gradient?: Gradient
    stroke?: Stroke
    shadow?: Shadow
    corners: RoundedCorners = RoundedCorners.Zero
    padding: Indents = Indents.Zero
    margin: Indents = Indents.Zero

    transforms?: VisualTransforms
    filters?: VisualFilters

    // Geometry
    x: number = 0
    y: number = 0
    width: number = 0
    height: number = 0
    minWidth: number = 0
    minHeight: number = 0
    maxWidth: number = Number.POSITIVE_INFINITY
    maxHeight: number = Number.POSITIVE_INFINITY
    widthPercent: number = NaN
    heightPercent: number = NaN
    widthPolicy: SizePolicy = SizePolicy.Fixed
    heightPolicy: SizePolicy = SizePolicy.Fixed

    zIndex?: int
    flowWeight: number = 0

    // Behavior
    focusable: boolean = false
    hoverable: boolean = true
    clippable: boolean = false
    consumeEvents: boolean = false
    responseArea?: ResponseArea
    cursor: Cursor = Cursor.Inherit
    hapticFeedback?: HapticScene

    // ComponentNotifications
    onFocus?: (event: ComponentEvent) => void
    onAppear?: (event: ComponentEvent) => void
    onDispose?: (event: ComponentEvent) => void
    onMove?: (event: ComponentBoundsChangedEvent) => void
    onResize?: (event: ComponentBoundsChangedEvent) => void
    onBoundsChange?: (event: ComponentBoundsChangedEvent) => void
    onVisibleAreaChange?: (event: ComponentVisibleAreaChangedEvent) => void
    onKeyDown?: (event: KeyboardEvent) => void
    onKeyUp?: (event: KeyboardEvent) => void
    onTextInput?: (event: TextInputEvent) => void
    onPointerDown?: (event: PointerEvent) => void
    onPointerUp?: (event: PointerEvent) => void
    onPointerLongPress?: (event: PointerEvent) => void
    onClick?: (event: PointerEvent) => void
    onDoubleClick?: (event: PointerEvent) => void
    onPointerMove?: (event: PointerEvent) => void
    onPointerDrag?: (event: PointerEvent) => void
    onPointerEnter?: (event: PointerEvent) => void
    onPointerLeave?: (event: PointerEvent) => void
    onPointerScroll?: (event: PointerEvent) => void
    onDragEnter?: (event: PointerEvent) => void
    onDragLeave?: (event: PointerEvent) => void
    onDrop?: (event: PointerEvent, data: DropData<object> | undefined) => void
    dragData?: DropData<object>
    onMultiPointerMove?: (multiEvent: MultiPointerEvent) => void
    onMultiPointerDown?: (multiEvent: MultiPointerEvent) => void
    onMultiPointerUp?: (multiEvent: MultiPointerEvent) => void
    onPinchGesture?: (event: PointerEventWithGesture<PinchGesture>) => void
    onRotateGesture?: (event: PointerEventWithGesture<RotateGesture>) => void
    onTranslateGesture?: (event: PointerEventWithGesture<TranslateGesture>) => void
    onSwipeGesture?: (event: PointerEventWithGesture<SwipeGesture>) => void
    onCustomGesture?: (event: PointerEvent) => void
    beforeAnyPointerEvents? : (triggeredEvent: PointerEvent, events: GestureOrEvent[]) => void
    // todo: add more listeners for style changes
    onStyleFocusableChanged?: (style: Style) => void

    /**
     * This method applies the collected style changes.
     * If there are no changes, all properties ​​should be set to default values.
     * @param style  a `Style` object with the collected style changes or `undefined`, if there are no changes
     */
    assignStyle(style?: Style): void {
        this.visible = style?.visible !== false
        this.sticky = style?.sticky === true
        this.rtl = style?.rtl === true
        this.verticalAlignment = getVertical(style?.verticalAlignment, style?.alignment) ?? VerticalAlignment.Center
        this.horizontalAlignment = getHorizontal(style?.horizontalAlignment, style?.alignment) ?? HorizontalAlignment.Center

        // Graphics
        this.color = style?.backgroundColor ?? style?.color ?? Color.Transparent
        // textColor is a friendlier alias for foreground
        this.foreground = style?.foreground ?? style?.textColor
        this.gradient = style?.gradient
        this.stroke = style?.stroke
        this.shadow = style?.shadow
        this.corners = style?.corners ?? RoundedCorners.Zero
        this.padding = style?.padding ?? Indents.Zero
        this.margin = style?.margin ?? Indents.Zero

        this.filters = style?.filters
        // Shorthand: style.opacity merges into filters
        const styleOpacity = style?.opacity
        if (styleOpacity !== undefined) {
            let flt = this.filters
            if (flt === undefined) {
                flt = makeFilters()
                this.filters = flt
            }
            flt.opacity(styleOpacity)
        }
        this.transforms = style?.transforms

        // Geometry
        this.minWidth = getValidMin("minWidth", style?.minWidth ?? style?.minSize?.width)
        this.minHeight = getValidMin("minHeight", style?.minHeight ?? style?.minSize?.height)
        this.maxWidth = getValidMax("maxWidth", this.minWidth, style?.maxWidth ?? style?.minSize?.width)
        this.maxHeight = getValidMax("maxHeight", this.minHeight, style?.maxHeight ?? style?.minSize?.height)
        // update the position only if it is specified by the user (because of layout)
        const x = style?.x ?? style?.position?.x?.toDouble()
        if (x !== undefined) this.x = x
        const y = style?.y ?? style?.position?.y?.toDouble()
        if (y !== undefined) this.y = y
        // update the width only if it is specified by the user (because of layout)
        const widthSpec = style?.widthSpec?.trim()
        if (widthSpec === undefined) {
            const width = style?.width ?? style?.size?.width
            if (width !== undefined && isFinite(width)) {
                this.width = width
                this.widthPolicy = SizePolicy.Fixed
            } else {
                this.width = 0
                this.widthPolicy = style?.widthPolicy ?? style?.sizePolicy ?? SizePolicy.Stretched
                this.widthPercent = NaN
            }
        } else if (endsWith(widthSpec, '%')) {
            this.widthPolicy = SizePolicy.Stretched
            this.widthPercent = parseNumber(widthSpec.substring(0, widthSpec.length - 1), "widthSpec")
        } else if (widthSpec === 'auto' || widthSpec === 'wrap' || widthSpec === 'wrap_content') {
            this.widthPolicy = SizePolicy.Wrapped
            this.width = 0
            this.widthPercent = NaN
        } else if (widthSpec === 'stretch' || widthSpec === 'match_parent') {
            this.widthPolicy = SizePolicy.Stretched
            this.widthPercent = NaN
        } else {
            this.widthPolicy = SizePolicy.Fixed
            this.width = parseNumber(widthSpec, "widthSpec")
        }
        // update the height only if it is specified by the user (because of layout)
        const heightSpec = style?.heightSpec?.trim()
        if (heightSpec === undefined) {
            const height = style?.height ?? style?.size?.height
            if (height !== undefined && isFinite(height)) {
                this.height = height
                this.heightPolicy = SizePolicy.Fixed
            } else {
                this.height = 0
                this.heightPolicy = style?.heightPolicy ?? style?.sizePolicy ?? SizePolicy.Stretched
                this.heightPercent = NaN
            }
        } else if (endsWith(heightSpec, '%')) {
            this.heightPolicy = SizePolicy.Stretched
            this.heightPercent = parseNumber(heightSpec.substring(0, heightSpec.length - 1), "heightSpec")
        } else if (heightSpec === 'auto' || heightSpec === 'wrap' || heightSpec === 'wrap_content') {
            this.heightPolicy = SizePolicy.Wrapped
            this.height = 0
            this.heightPercent = NaN
        } else if (heightSpec === 'stretch' || heightSpec === 'match_parent') {
            this.heightPolicy = SizePolicy.Stretched
            this.heightPercent = NaN
        } else {
            this.heightPolicy = SizePolicy.Fixed
            this.height = parseNumber(heightSpec, "heightSpec")
        }

        this.zIndex = style?.zIndex ?? style?.zOrder ?? 0
        this.flowWeight = style?.flowWeight ?? 0

        // Behavior
        this.focusable = style?.focusable === true
        this.hoverable = style?.hoverable !== false
        this.clippable = style?.clippable === true
        this.consumeEvents = style?.consumeEvents === true
        this.responseArea = style?.responseArea

        // Cursor
        this.cursor = style?.cursor ?? Cursor.Inherit
        this.hapticFeedback = style?.hapticFeedback

        // ComponentNotifications
        this.onFocus = style?.onFocus
        this.onAppear = style?.onAppear
        this.onDispose = style?.onDispose
        this.onMove = style?.onMove
        this.onResize = style?.onResize
        this.onBoundsChange = style?.onBoundsChange
        this.onVisibleAreaChange = style?.onVisibleAreaChange
        this.onKeyDown = style?.onKeyDown
        this.onKeyUp = style?.onKeyUp
        this.onTextInput = style?.onTextInput
        this.onPointerDown = style?.onPointerDown
        this.onPointerUp = style?.onPointerUp
        this.onPointerLongPress = style?.onPointerLongPress
        this.onClick = style?.onClick
        this.onDoubleClick = style?.onDoubleClick
        this.onPointerMove = style?.onPointerMove
        this.onPointerDrag = style?.onPointerDrag
        this.onPointerEnter = style?.onPointerEnter
        this.onPointerLeave = style?.onPointerLeave
        this.onDragEnter = style?.onDragEnter
        this.onDragLeave = style?.onDragLeave
        this.onPointerScroll = style?.onPointerScroll
        this.onDrop = style?.onDrop
        this.dragData = style?.dragData
        this.onMultiPointerDown = style?.onMultiPointerDown
        this.onMultiPointerUp = style?.onMultiPointerUp
        this.onMultiPointerMove = style?.onMultiPointerMove
        this.onPinchGesture = style?.onPinchGesture
        this.onRotateGesture = style?.onRotateGesture
        this.onCustomGesture = style?.onCustomGesture
        this.beforeAnyPointerEvents = style?.beforeAnyPointerEvents
        this.onTranslateGesture = style?.onTranslateGesture
        this.onSwipeGesture = style?.onSwipeGesture
        this.onStyleFocusableChanged = style?.onStyleFocusableChanged
    }
}

/**
 * This method appends all properties defined in the source style into the target style.
 * @param target - a `Style` object used to collect all changes from other styles
 * @param source - a `Style` object containing some style properties to apply
 */
export function appendDefinedStyle(target: Style, source: Style): void {
    if (source.visible !== undefined) target.visible = source.visible
    if (source.sticky !== undefined) target.sticky = source.sticky
    if (source.rtl !== undefined) target.rtl = source.rtl
    const verticalAlignment = getVertical(source.verticalAlignment, source.alignment)
    if (verticalAlignment != undefined) target.verticalAlignment = verticalAlignment
    const horizontalAlignment = getHorizontal(source.horizontalAlignment, source.alignment)
    if (horizontalAlignment != undefined) target.horizontalAlignment = horizontalAlignment

    // Graphics
    const color = source.backgroundColor ?? source.color
    if (color !== undefined) target.color = color
    if (source.foreground !== undefined || source.textColor !== undefined) target.foreground = source.foreground ?? source.textColor
    if (source.gradient !== undefined) target.gradient = source.gradient /// null for disabling
    if (source.stroke !== undefined) target.stroke = source.stroke /// null for disabling
    if (source.shadow !== undefined) target.shadow = source.shadow /// null for disabling
    if (source.corners !== undefined) target.corners = source.corners
    if (source.padding !== undefined) target.padding = source.padding
    if (source.margin !== undefined) target.margin = source.margin

    // Geometry
    if (source.widthSpec !== undefined) {
        target.width = undefined
        target.widthSpec = source.widthSpec
        target.widthPolicy = undefined
    } else {
        const width = source.width ?? source.size?.width
        const policy = source.widthPolicy ?? source.sizePolicy
        if (width !== undefined || policy !== undefined) {
            target.width = width
            target.widthSpec = undefined
            target.widthPolicy = policy
        }
    }
    if (source.heightSpec !== undefined) {
        target.height = undefined
        target.heightSpec = source.heightSpec
        target.heightPolicy = undefined
    } else {
        const height = source.height ?? source.size?.height
        const policy = source.heightPolicy ?? source.sizePolicy
        if (height !== undefined || policy !== undefined) {
            target.height = height
            target.heightSpec = undefined
            target.heightPolicy = policy
        }
    }
    const minWidth = source.minWidth ?? source.minSize?.width
    if (minWidth !== undefined) target.minWidth = minWidth
    const minHeight = source.minHeight ?? source.minSize?.height
    if (minHeight !== undefined) target.minHeight = minHeight
    const maxWidth = source.maxWidth ?? source.maxSize?.width
    if (maxWidth !== undefined) target.maxWidth = maxWidth
    const maxHeight = source.maxHeight ?? source.maxSize?.height
    if (maxHeight !== undefined) target.maxHeight = maxHeight
    const x = source.x ?? source.position?.x?.toDouble()
    if (x !== undefined) target.x = x
    const y = source.y ?? source.position?.y?.toDouble()
    if (y !== undefined) target.y = y
    if (source.flowWeight !== undefined) target.flowWeight = source.flowWeight

    // Style
    if (source.color !== undefined) target.color = source.color
    /// if (source.clipFactory !== undefined) target.clipFactory = source.clipFactory
    if (source.clipPath !== undefined) target.clipPath = source.clipPath
    if (source.filters !== undefined) target.filters = joinFilters(source.filters, target.filters)
    // Opacity shorthand: apply directly. Replaces any previous opacity from prior merges.
    // VisualFilters.opacity() appends, so if opacity was already set in a previous
    // appendDefinedStyle call, it layers. Avoid calling mergeStyles({opacity:..}, {opacity:..}).
    const srcOpacity = source.opacity
    if (srcOpacity !== undefined) {
        let flt = target.filters
        if (flt === undefined) {
            flt = makeFilters()
            target.filters = flt
        }
        flt.opacity(srcOpacity)
    }
    if (source.transforms !== undefined) target.transforms = joinTransforms(source.transforms)
    const zIndex = source.zIndex ?? source.zOrder
    if (zIndex !== undefined) target.zIndex = zIndex
    if (source.cursor !== undefined) target.cursor = source.cursor
    if (source.hapticFeedback !== undefined) target.hapticFeedback = source.hapticFeedback

    // Behavior
    if (source.focusable !== undefined) target.focusable = source.focusable
    if (source.hoverable !== undefined) target.hoverable = source.hoverable
    if (source.clippable !== undefined) target.clippable = source.clippable
    if (source.consumeEvents !== undefined) target.consumeEvents = source.consumeEvents
    if (source.responseArea !== undefined) target.responseArea = source.responseArea

    // ComponentNotifications
    target.onFocus = applyListener<ComponentEvent>(target.onFocus, source.onFocus)
    target.onAppear = applyListener<ComponentEvent>(target.onAppear, source.onAppear)
    target.onDispose = applyListener<ComponentEvent>(target.onDispose, source.onDispose)
    target.onMove = applyListener<ComponentBoundsChangedEvent>(target.onMove, source.onMove)
    target.onResize = applyListener<ComponentBoundsChangedEvent>(target.onResize, source.onResize)
    target.onBoundsChange = applyListener<ComponentBoundsChangedEvent>(target.onBoundsChange, source.onBoundsChange)
    target.onVisibleAreaChange = applyListener<ComponentVisibleAreaChangedEvent>(target.onVisibleAreaChange, source.onVisibleAreaChange)
    target.onKeyDown = applyListener<KeyboardEvent>(target.onKeyDown, source.onKeyDown)
    target.onKeyUp = applyListener<KeyboardEvent>(target.onKeyUp, source.onKeyUp)
    target.onTextInput = applyListener<TextInputEvent>(target.onTextInput, source.onTextInput)
    target.onPointerDown = applyListener<PointerEvent>(target.onPointerDown, source.onPointerDown)
    target.onPointerUp = applyListener<PointerEvent>(target.onPointerUp, source.onPointerUp)
    target.onPointerLongPress = applyListener<PointerEvent>(target.onPointerLongPress, source.onPointerLongPress)
    target.onClick = applyListener<PointerEvent>(target.onClick, source.onClick)
    target.onDoubleClick = applyListener<PointerEvent>(target.onDoubleClick, source.onDoubleClick)
    target.onPointerMove = applyListener<PointerEvent>(target.onPointerMove, source.onPointerMove)
    target.onPointerDrag = applyListener<PointerEvent>(target.onPointerDrag, source.onPointerDrag)
    target.onPointerEnter = applyListener<PointerEvent>(target.onPointerEnter, source.onPointerEnter)
    target.onPointerLeave = applyListener<PointerEvent>(target.onPointerLeave, source.onPointerLeave)
    target.onDragEnter = applyListener<PointerEvent>(target.onDragEnter, source.onDragEnter)
    target.onDragLeave = applyListener<PointerEvent>(target.onDragLeave, source.onDragLeave)
    target.onPointerScroll = applyListener<PointerEvent>(target.onPointerScroll, source.onPointerScroll)
    if (source.onDrop !== undefined) target.onDrop = source.onDrop
    if (source.dragData !== undefined) target.dragData = source.dragData
    target.onMultiPointerUp = applyListener<MultiPointerEvent>(target.onMultiPointerUp, source.onMultiPointerUp)
    target.onMultiPointerDown = applyListener<MultiPointerEvent>(target.onMultiPointerDown, source.onMultiPointerDown)
    target.onMultiPointerMove = applyListener<MultiPointerEvent>(target.onMultiPointerMove, source.onMultiPointerMove)
    target.onPinchGesture = applyListener<PointerEventWithGesture<PinchGesture>>(target.onPinchGesture, source.onPinchGesture)
    target.onRotateGesture = applyListener<PointerEventWithGesture<RotateGesture>>(target.onRotateGesture, source.onRotateGesture)
    target.onTranslateGesture = applyListener<PointerEventWithGesture<TranslateGesture>>(target.onTranslateGesture, source.onTranslateGesture)
    target.onSwipeGesture = applyListener<PointerEventWithGesture<SwipeGesture>>(target.onSwipeGesture, source.onSwipeGesture)
    target.onCustomGesture = applyListener<PointerEvent>(target.onCustomGesture, source.onCustomGesture)
    target.onStyleFocusableChanged = applyListener<Style>(target.onStyleFocusableChanged, source.onStyleFocusableChanged)
    target.beforeAnyPointerEvents = applyListener2<PointerEvent, GestureOrEvent[]>(target.beforeAnyPointerEvents, source.beforeAnyPointerEvents)
}

function getValid(name: string, value: number, min: number): number {
    if (isNaN(value)) throw new Error(name + " is not a number")
    if (value < min) console.log(name + " is less than " + min + ": " + value)
    return Math.max(min, value)
}

function getValidMax(name: string, min: number, max?: number): number {
    return max === undefined ? Number.POSITIVE_INFINITY : getValid(name, max, min)
}

function getValidMin(name: string, min?: number): number {
    return min === undefined ? 0 : getValid(name, min, 0)
}

function getVertical(valign?: VerticalAlignment, align?: Alignment): VerticalAlignment | undefined {
    return valign === undefined && align !== undefined ? verticalAlignment(align) : valign
}

function getHorizontal(halign?: HorizontalAlignment, align?: Alignment): HorizontalAlignment | undefined {
    return halign === undefined && align !== undefined ? horizontalAlignment(align) : halign
}

function applyListener<Event>(first?: Listener<Event>, second?: Listener<Event>): Listener<Event> | undefined {
    return !first ? second : !second ? first : createListener<Event>(first, second)
}

function applyListener2<First, Second>(first?: Listener2<First, Second>, second?: Listener2<First, Second>): Listener2<First, Second> | undefined {
    return !first ? second : !second ? first : createListener2<First, Second>(first, second)
}

function createListener<Event>(first: Listener<Event>, second: Listener<Event>): Listener<Event> {
    return (event: Event) => {
        first(event)
        second(event)
    }
}

function createListener2<First, Second>(first: Listener2<First, Second>, second: Listener2<First, Second>): Listener2<First, Second> {
    return (f: First, s: Second) => {
        first(f, s)
        second(f, s)
    }
}
