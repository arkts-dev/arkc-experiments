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

import { Type } from "arkruntime";

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    NodeAttach,
    RuntimeProfiler,
    contextLocalValue,
    contextLocalScope,
    contextNode,
    remember,
} from 'arkui.incremental.runtime'
import { Color, } from "../graphics/color"
import { FontLoader, } from "../graphics/fonts"
import {
    HorizontalAlignment,
    VerticalAlignment
} from "../layout/alignment"
import { DamageTracker } from "../render/damage"

import {
    Canvas,
    Drawer,
    Redrawer,
    DamageInfo,
    PointerEvent,
    MultiPointerEvent,
    PointerEventType,
    InputTextEventType,
    MouseEventButton,
    KeyboardModifiers,
    ModifierTracker,
    KeyboardEvent,
    KeyboardEventType,
    toTextInputEvent,
    getTimestamp,
    FrameData,
    Paint,
    Font,
    PaintMode,
    Rectangle,
    ParagraphBuilder,
    ParagraphStyle,
    TextStyle,
    Platform,
} from "arktsx.graphics"

import {
    ComponentType
} from "../components/types"

import {
    ComponentNode,
    UseStyle,
    OnFocus,
    UseComponentInfo,
} from "../components/component"
import {
    UseBoxLayout,
} from "../layout/box"
import {
    AppImpl,
} from "./application"

import {
    ComponentEvent,
    ComponentEventType
} from "../components/style"

import { MutableSize, Size } from "../layout/size"
import { MutablePosition, Position } from "../layout/position"
import { SizePolicy } from "../layout/policy"
import { InternalNamedStates } from "../utils/names"
import { PointerEventHandler } from "./eventHandlers/pointerEventHandler"
import { KeyboardEventHandler } from "./eventHandlers/keyboardEventHandler"
import { DropData, DataType } from "../gestures"

import {
    LayersDataStorage
} from "./eventHandlers/layerData"

import { View } from "./view"
import { SemanticDrawer } from "../accessibility/semantic-drawer"

import {
    Focusable,
    FocusManager,
    FocusEventHandler
} from "./eventHandlers/focusEventHandler"
import { AppWindowState, AppWindowStateImpl } from "./appWindow"
import { uiInspectorEnabled } from "../utils/uiInspector"
import { FlowLayoutImpl } from "../layout/flow"
import { ActionFlags } from "./actionFlags"
import { Ref, ComponentFlagData, getOrCreateData } from "./application"
import { maybeDrawStats } from "../utils/overlay"
import { ThemeStyle } from '../theme'
import { MemoryPressure, MemoryLevel } from "../memory/pressure"

@memo
export function AmbientWindow(): WindowContext {
    return contextLocalValue<WindowContext>(InternalNamedStates.CURRENT_WINDOW)
}

export interface WindowContext extends FocusManager {
    redrawer: Redrawer
    root(): ComponentNode

    /**
     * Current window X position on screen.
     */
    readonly windowX: int

    /**
     * Current window Y position on screen.
     */
    readonly windowY: int

    /**
     * Set window title on platforms where this operation is supported.
     */
    changeFrameTitle(title: string): void

    /**
     * Show or hide application's frame on platforms where this operation is supported.
     */
    changeFrameVisibility(value: boolean): void

    /**
     * Focus application's frame on platforms where this operation is supported.
     */
    focusFrame(): void

    /**
     * Resize application's frame on platforms where this operation is supported.
     */
    resizeFrame(width: int, height: int): void

    /**
     * Move application's frame to specific coordinates on platforms where this operation is supported.
     */
    moveFrame(x: int, y: int): void

    /**
     * Start interactive window move on platforms where this operation is supported.
     * Display server-agnostic - the native layer handles platform differences:
     * - On Wayland: uses xdg_toplevel_move for smooth compositor-managed dragging
     * - On X11: uses window manager for title bar drag or fallback positioning
     * - On other platforms: logs unsupported message
     */
    startInteractiveMove(): void

    /**
     * Register a global handler for external file drops (OS-level drag and drop).
     * The handler receives an array of file paths.
     */
    setGlobalDropHandler(handler?: (paths: string[]) => void): void

    /**
     * Register callbacks for window focus gain/loss (app switched to
     * foreground/background on windowed platforms). Pass undefined to clear.
     * A single slot: a second registrant replaces the first — use
     * addFocusLostObserver/removeFocusLostObserver to coexist.
     */
    setFocusHandlers(onFocusGain?: () => void, onFocusLost?: () => void): void

    /**
     * Observe focus loss without occupying setFocusHandlers' single slot:
     * multiple observers compose (e.g. several video surfaces each pausing
     * themselves). Remove on dispose.
     */
    addFocusLostObserver(observer: () => void): void

    /** Remove an observer registered with addFocusLostObserver (no-op when absent). */
    removeFocusLostObserver(observer: () => void): void
}

/**
 * Window alignment relative to the current screen.
 */
export enum WindowPlacement {
    /**
     * Default placement - current OS set location of the window.
     */
    Default = 0,
    /**
     * Window is located due to specified X and Y coordinates.
     */
    Specified = 1,
    /**
     * Window is located at start-top position of the current screen.
     */
    StartTop = 17,
    /**
     * Window is located at start-center position of the current screen.
     */
    StartCenter = 18,
    /**
     * Window is located at start-bottom position of the current screen.
     */
    StartBottom = 19,
    /**
     * Window is located at center-top position of the current screen.
     */
    CenterTop = 33,
    /**
     * Window is located at center position of the current screen.
     */
    Center = 34,
    /**
     * Window is located at center-bottom position of the current screen.
     */
    CenterBottom = 35,
    /**
     * Window is located at end-top position of the current screen.
     */
    EndTop = 49,
    /**
     * Window is located at end-center position of the current screen.
     */
    EndCenter = 50,
    /**
     * Window is located at end-bottom position of the current screen.
     */
    EndBottom = 51,
}

export enum WindowMode {
    /**
     * Window is float.
     */
    Floating = 0,
    /**
     * Window is maximized.
     */
    Maximized = 64,
    /**
     * Window is minimized.
     */
    Minimized = 128,
    /**
     * Window is in fullscreen mode.
     */
    Fullscreen = 256
}

/**
 * Which monitor a window mode request targets.
 *
 * [Primary] and [Secondary] are *roles*, resolved against the platform's own
 * enumeration at request time (see `resolve_monitor` in the GLFW backend):
 * Primary is the monitor the OS/compositor calls primary, Secondary is the
 * first monitor that is not it. Neither is a hardcoded index — enumeration
 * order is not a stable identity across backends or replugs. Values from 2 up
 * are literal 0-based indices, for the 3+ monitor case.
 *
 * Pass a value as an `int` where a monitor is expected
 * (`WindowMonitor.Secondary.valueOf()`). Ignored by every mode except
 * [WindowMode.Fullscreen].
 */
export enum WindowMonitor {
    /**
     * Leave the window on the monitor it currently occupies; the primary
     * monitor when that is unknown. Under Wayland a windowed window has no
     * queryable position, so this always resolves to the primary monitor —
     * name the monitor explicitly to place a deck on a second screen.
     */
    Auto = -1,
    /**
     * The platform's primary monitor.
     */
    Primary = 0,
    /**
     * The first monitor that is not the primary one — the natural target for a
     * billboard/kiosk deck shown on a TV beside the operator's screen. Falls
     * back to the primary monitor on single-monitor systems.
     */
    Secondary = 1
}

/**
 * Native frame event kinds (mirror of FrameEventType in redrawer-peer-base.h).
 * The mode kinds intentionally share WindowMode's bit layout, so a mode event
 * value converts to a WindowMode without a mapping table.
 */
export enum FrameEventKind {
    Restore = 0,
    Close = 2,
    Focus = 4,
    Unfocus = 8,
    /** Host-reported memory pressure (see MemoryPressure): mirror of the native FrameEventType. */
    LowMemory = 16,
    CriticalMemory = 32,
    Maximize = 64,
    Minimize = 128,
    Fullscreen = 256,
}

export interface WindowState {
    readonly x: int
    readonly y: int
    readonly width: int
    readonly height: int
    readonly size: Size
    readonly position: Position
    readonly mode: WindowMode
}

/**@internal */
export class WindowStateImpl implements WindowState {
    private state: AppWindowState | undefined
    attachState(state: AppWindowStateImpl): void {
        this.state = state
    }

    get x(): int {
        return this.state?.x.value ?? 0
    }

    get y(): int {
        return this.state?.y.value ?? 0
    }

    get width(): int {
        return this.state?.width.value ?? 0
    }

    get height(): int {
        return this.state?.height.value ?? 0
    }

    get size(): Size {
        return new Size(this.width, this.height)
    }

    get position(): Position {
        return new Position(this.x.toFloat(), this.y.toFloat())
    }

    get mode(): WindowMode {
        return this.state?.mode.value ?? WindowMode.Floating
    }
}

export interface WindowOptions {
    /**
     * Window identity — stable string identifier for lookups (frame capture, click injection).
     * If unset, window is addressable only by integer index.
     */
    // @SuppressWarnings("optional-interface-property")
    id?: string
    /**
     * Window state.
     */
    // @SuppressWarnings("optional-interface-property")
    state?: WindowState
    /**
     * Window title.
     */
    // @SuppressWarnings("optional-interface-property")
    title?: string
    /**
     * Window size.
     */
    size: Size
    /**
     * Window width.
     */
    width: int
    /**
     * Window height.
     */
    height: int
    /**
     * Window mode. Could be minimized, maximized, float or in fullscreen.
     */
    // @SuppressWarnings("optional-interface-property")
    mode?: WindowMode
    /**
     * Monitor a fullscreen [mode] targets — a [WindowMonitor] value. Applied to
     * this window's mode requests, so a later toggle back to fullscreen returns
     * to the same screen. Defaults to [WindowMonitor.Auto].
     */
    // @SuppressWarnings("optional-interface-property")
    monitor?: int
    /**
     * Window position in screen space.
     */
    // @SuppressWarnings("optional-interface-property")
    position?: Position
    /**
     * Window X coordinate.
     */
    // @SuppressWarnings("optional-interface-property")
    x?: int
    /**
     * Window Y coordinate.
     */
    // @SuppressWarnings("optional-interface-property")
    y?: int
    /**
     * Window alignment when it first appears or alignment is changed.
     */
    // @SuppressWarnings("optional-interface-property")
    placement?: WindowPlacement
    /**
     * Window background color.
     */
    // @SuppressWarnings("optional-interface-property")
    color?: Color
    /**
     * Window visibility.
     */
    // @SuppressWarnings("optional-interface-property")
    visible?: boolean
    /**
     * Create Window undecorated - without system border.
     * Cannot be changed after window creation.
     */
    // @SuppressWarnings("optional-interface-property")
    undecorated?: boolean
    /**
     * Create Window with the ability to be placed above other regular windows.
     * Cannot be changed after window creation.
     */
    // @SuppressWarnings("optional-interface-property")
    alwaysOnTop?: boolean
    /**
     * Create Window focused or unfocused.
     */
    // @SuppressWarnings("optional-interface-property")
    focused?: boolean
    /**
     * Create Window that can be resizable or not.
     * Cannot be changed after window creation.
     */
    // @SuppressWarnings("optional-interface-property")
    resizable?: boolean
    /**
     * Allows to create Window with transparent framebuffer.
     * Cannot be changed after window creation.
     */
    // @SuppressWarnings("optional-interface-property")
    transparent?: boolean
    /**
     * Callback for an event when Windows is closed.
     */
    // @SuppressWarnings("optional-interface-property")
    onCloseRequest?: () => void
    /**
     * Callback for an event when Windows is gained focus.
     */
    // @SuppressWarnings("optional-interface-property")
    onFocusGain?: () => void
    /**
     * Callback for an event when Windows is lost focus.
     */
    // @SuppressWarnings("optional-interface-property")
    onFocusLost?: () => void
    /**
     * App-global key handler. The window node is the default focus target,
     * so this receives keyboard input regardless of inner focus — the natural
     * place for application-level shortcuts.
     */
    // @SuppressWarnings("optional-interface-property")
    onKeyDown?: (event: KeyboardEvent) => void
}

/**
 * Style for customizing window properties.
 */
export class WindowStyle implements WindowOptions {
    /** Window identity for stable lookups */
    id?: string
    /**
     * Window state.
     */
    state?: WindowState

    /**
     * Window mode. Could be minimized, maximized, float or in fullscreen.
     */
    mode?: WindowMode

    /**
     * Monitor a fullscreen mode targets — see [WindowOptions.monitor].
     */
    monitor?: int

    /**
     * Callback for an event when Windows is closed.
     */
    onCloseRequest?: () => void

    /**
     * Callback for an event when Windows is gained focus.
     */
    onFocusGain?: () => void

    /**
     * Callback for an event when Windows is lost focus.
     */
    onFocusLost?: () => void

    /**
     * App-global key handler — see WindowOptions.onKeyDown.
     */
    onKeyDown?: (event: KeyboardEvent) => void

    /**
     * Window title.
     */
    title?: string

    /**
     * Window background color.
     */
    color?: Color

    /**
     * Window visibility.
     */
    visible?: boolean

    /**
     * Create Window undecorated - without system border.
     * Cannot be changed after window creation.
     */
    undecorated?: boolean

    /**
     * Create Window with the ability to be placed above other regular windows.
     * Cannot be changed after window creation.
     */
    alwaysOnTop?: boolean

    /**
     * Create Window focused or unfocused.
     */
    focused?: boolean

    /**
     * Create Window that can be resizable or not.
     */
    resizable?: boolean

    /**
     * Allows to create Window with transparent framebuffer.
     */
    transparent?: boolean

    // position
    private _position?: MutablePosition

    /**
     * Window placement when it first appears or placement is changed.
     */
    placement?: WindowPlacement

    /**
     * Window position in screen space.
     */
    public get position(): Position | undefined {
        return this._position ? this._position!.getPosition() : undefined
    }
    /**
     * Window position in screen space.
     */
    public set position(value: Position | undefined) {
        if (value) {
            this.x = value.x.toInt()
            this.y = value.y.toInt()
        }
    }
    /**
     * Window X coordinate.
     */
    public get x(): int | undefined {
        return this._position ? this._position!.getX().toInt() : undefined
    }
    /**
     * Window X coordinate.
     */
    public set x(value: int | undefined) {
        // @SuppressWarnings("implicit-truthiness")
        if (value) {
            if (this._position === undefined) {
                this._position = new MutablePosition(value.toFloat(), 0)
            } else {
                if (value === this._position!.getX().toInt()) return
                this._position!.setX(value.toFloat())
            }
        }
    }

    /**
     * Window Y coordinate.
     */
    public get y(): int | undefined {
        return this._position ? this._position!.getY().toInt() : undefined
    }
    /**
     * Window Y coordinate.
     */
    public set y(value: int | undefined) {
        // @SuppressWarnings("implicit-truthiness")
        if (value) {
            if (this._position === undefined) {
                this._position = new MutablePosition(0, value.toFloat())
            } else {
                // @SuppressWarnings("mixed-numeric-comparison")
                if (value === this._position!.getY()) return
                this._position!.setY(value.toFloat())
            }
        }
    }

    // size
    private _size = new MutableSize(0, 0)

    /**
     * Window size.
     */
    public get size(): Size {
        return this._size.getSize()
    }
    /**
     * Window size.
     */
    public set size(value: Size) {
        this.width = value.width.toInt()
        this.height = value.height.toInt()
    }

    /**
     * Window width.
     */
    public get width(): int {
        return this._size.getWidth().toInt()
    }
    /**
     * Window width.
     */
    public set width(value: int) {
        if (value === this._size.getWidth()) return
        this._size.setWidth(value.toDouble())
    }

    /**
     * Window height.
     */
    public get height(): int {
        return this._size.getHeight().toInt()
    }
    /**
     * Window height.
     */
    public set height(value: int) {
        if (value === this._size.getHeight()) return
        this._size.setHeight(value.toDouble())
    }
}

@memo
export function UseWindowOptions(options: WindowOptions): void {
    const node = contextNode<WindowNode>(ComponentType.WindowNode)
    node.applyOptions(options)
}

@memo
export function Window(
    style: WindowStyle,
    @memo
    content?: () => void
): void {
    NodeAttach<WindowNode>(() => new WindowNode(style.title), (node: WindowNode) => {
        // Applied before attachToApplication: resetFocus() runs there and can
        // only focus the window when it is already focusable. The style also
        // carries the app-global key handler (copies nothing when undefined).
        UseStyle({ focusable: true, onKeyDown: style.onKeyDown })
        contextLocalScope(InternalNamedStates.CURRENT_WINDOW, node) {
            const application = contextLocalValue<AppImpl>(InternalNamedStates.APPLICATION)
            remember(() => {
                node.attachToApplication(application)
            })
            UseWindowOptions(style)
            UseComponentInfo({ name: "Window" })
            UseBoxLayout()
            UseStyle(ThemeStyle("Root"))
            UseStyle({ color: style.transparent === true ? Color.Transparent : style.color })
            OnFocus((event: ComponentEvent) => {
                if (event.type == ComponentEventType.FocusGet) {
                    // todo: check if it works
                } else {
                    // todo: check if it works
                }
            })
            content?.()
        }
    })
}

export class WindowDrawer implements Drawer {
    // @SuppressWarnings("late-initialization")
    redrawer!: Redrawer
    app: AppImpl
    window: WindowNode
    // @SuppressWarnings("late-initialization")
    pointerHandler!: PointerEventHandler
    // @SuppressWarnings("late-initialization")
    keyboardHandler!: KeyboardEventHandler
    private pointerDownCount: int = 0
    private modifierTracker: ModifierTracker = new ModifierTracker()
    private isPointerPressed = false
    private currentModifiers: KeyboardModifiers = KeyboardModifiers.Empty
    private longPressTimerId: int = -1
    private longPressDownX: int = 0
    private longPressDownY: int = 0
    // @SuppressWarnings("late-initialization")
    private view!: View
    /** Global handler for external file drops (OS-level drag and drop) */
    globalDropHandler?: (paths: string[]) => void

    /** Expose the semantic drawer for a11y queries and grasp */
    getSemanticDrawer(): SemanticDrawer {
        return this.view.semanticDrawer
    }

    private isDisposed: boolean = false

    constructor(app: AppImpl, window: WindowNode, redrawer: Redrawer) {
        this.app = app
        this.window = window
        this.redrawer = redrawer
        this.init(window.layersData)
    }

    init(layersData: LayersDataStorage): void {
        this.view = new View(this.window, this.redrawer.headless)
        layersData.attachView(this.view)
        this.pointerHandler = new PointerEventHandler(this.window, layersData)

        // Wire a11y click dispatch: when TalkBack triggers a Click action,
        // synthesize a PointerEvent.Up at the node's center and route through
        // the normal pointer event pipeline.
        this.view.enableA11yClickRouting((x: int, y: int) => {
            this.onClick(1, [x], [y], 0, 0, 1, 0)
        })

        this.keyboardHandler = new KeyboardEventHandler(this.window, layersData)
        this.keyboardHandler.addOnKeyboardEvent((event: KeyboardEvent) => {
            ActionFlags.onKeyboardEvent(event)
        })
        // App-global keys must fire regardless of inner focus: the focused
        // node can be missing (startup) or live in a since-disposed page
        // (slide/content swaps), so the window style handler is routed as a
        // root handler — before and independent of focus dispatch. Down
        // events only, matching the focused onKeyDown semantics (root
        // handlers otherwise see key releases too).
        this.keyboardHandler.addOnKeyboardEvent((event: KeyboardEvent): void => {
            if (event.consumed) return
            if (event.type != KeyboardEventType.Down) return
            this.window.style?.onKeyDown?.(event)
        })
    }

    redraw(): void {
        if (this.isDisposed) return
        this.redrawer.needRedraw()
    }
    onResize(width: int, height: int): void {
        if (this.isDisposed) return
        console.log(`[WindowDrawer] resize ${width} ${height}`)
        this.width = width
        this.height = height
        this.window.state.onSizeChanged(width, height)
        // A resize callback also fires on surface recreation with unchanged
        // dimensions (Android pause/resume): the backbuffer is gone, so the
        // next frame must be recorded and presented in full.
        this.view.forceFullRedraw()
        this.redraw()
    }
    onText(text: string): void {
        if (this.isDisposed) return
        this.keyboardHandler.onTextInputEvent(
            toTextInputEvent(InputTextEventType.Commit, 1, text)
        )
        this.redraw()
    }
    onKey(key: int, modifiers: int, isPressed: int): void {
        if (this.isDisposed) return
        const event = this.modifierTracker.toKeyboardEvent(key, isPressed)
        this.currentModifiers = event.modifiers
        this.keyboardHandler.onKeyboardEvent(event)
    }
    onClick(count: int, xValues: int[], yValues: int[], tap: int, target: int, button: int, modifiers: int): void {
        if (this.isDisposed) return
        // Use native modifiers from click event, fall back to tracked keyboard modifiers
        const clickModifiers = modifiers != 0 ? new KeyboardModifiers(modifiers) : this.currentModifiers
        // tap: 1 = down, 0 = up
        if (tap == 1) {
            this.pointerDownCount += count
        } else {
            this.pointerDownCount -= count
            if (this.pointerDownCount < 0) {
                this.pointerDownCount = 0
            }
        }
        this.isPointerPressed = this.pointerDownCount > 0

        const eventType = tap == 1 ? PointerEventType.Down : PointerEventType.Up
        const timestamp = getTimestamp()

        // Long press gesture: schedule on Down, cancel on Up
        if (tap == 1 && count == 1) {
            const lpTimestamp = timestamp
            const lpX = xValues[0]
            const lpY = yValues[0]
            const lpButton = button == 1 ? MouseEventButton.ButtonLeft : button == 2 ? MouseEventButton.ButtonRight : MouseEventButton.Unknown
            const lpModifiers = clickModifiers
            const dispatcher = this.app.getDispatcher()
            const self = this
            this.longPressDownX = xValues[0]
            this.longPressDownY = yValues[0]
            this.longPressTimerId = dispatcher.setTimeout((): void => {
                self.pointerHandler.onPointerEvent(
                    new PointerEvent(lpX, lpY, 0, 0, 0, 0, PointerEventType.LongPress, lpButton, lpTimestamp, lpModifiers)
                )
                self.longPressTimerId = -1
                self.redraw()
            }, PointerEventHandler.LONG_CLICK_DELAY)
        } else if (tap == 0) {
            if (this.longPressTimerId >= 0) {
                this.app.getDispatcher().clearTimeout(this.longPressTimerId)
                this.longPressTimerId = -1
            }
        }

        if (count == 1) {
            // Single pointer event
            this.pointerHandler.onPointerEvent(
                new PointerEvent(
                    xValues[0], yValues[0], 0, 0, 0, 0,
                    eventType,
                    button == 1 ? MouseEventButton.ButtonLeft : button == 2 ? MouseEventButton.ButtonRight : button == 4 ? MouseEventButton.ButtonMiddle : MouseEventButton.Unknown,
                    timestamp,
                    clickModifiers
                )
            )
        } else {
            // Multi-pointer event
            const deltaXValues = new Array<int>(count).fill(0)
            const deltaYValues = new Array<int>(count).fill(0)
            this.pointerHandler.onMultiPointerEvent(
                new MultiPointerEvent(
                    xValues,
                    yValues,
                    0, // globalX
                    0, // globalY
                    deltaXValues,
                    deltaYValues,
                    target, // targetPointer
                    eventType,
                    timestamp
                )
            )
        }
        this.redraw()
    }
    onScroll(x: int, y: int, deltaX: int, deltaY: int): void {
        if (this.isDisposed) return
        this.pointerHandler.onPointerEvent(new PointerEvent(
            x, y, x, y, deltaX, deltaY,
            PointerEventType.Scroll,
            MouseEventButton.Unknown,
            getTimestamp(),
            this.currentModifiers
        ))
        this.redraw()
    }
    onMove(count: int, xValues: int[], yValues: int[]): void {
        if (this.isDisposed) return
        const timestamp = getTimestamp()
        // For multitouch (count > 1), always send Move events for gesture recognition
        // Single pointer drag uses Drag events
        const eventType = count > 1 ? PointerEventType.Move : (this.isPointerPressed ? PointerEventType.Drag : PointerEventType.Move)

        // Cancel long press timer only on significant drag (> 20px)
        // Small finger movements during a hold should not cancel long press
        if (eventType === PointerEventType.Drag && this.longPressTimerId >= 0 && count >= 1) {
            const dx = xValues[0] - this.longPressDownX
            const dy = yValues[0] - this.longPressDownY
            if (dx * dx + dy * dy > 400) { // 20px threshold
                this.app.getDispatcher().clearTimeout(this.longPressTimerId)
                this.longPressTimerId = -1
            }
        }

        if (count == 1) {
            this.pointerHandler.onPointerEvent(new PointerEvent(
                xValues[0], yValues[0], xValues[0], yValues[0], 0, 0,
                eventType,
                MouseEventButton.Unknown,
                timestamp,
                this.currentModifiers
            ))
        } else {
            const deltaXValues = new Array<int>(count).fill(0)
            const deltaYValues = new Array<int>(count).fill(0)
            this.pointerHandler.onMultiPointerEvent(
                new MultiPointerEvent(
                    xValues,
                    yValues,
                    0, // globalX
                    0, // globalY
                    deltaXValues,
                    deltaYValues,
                    0, // targetPointer
                    eventType,
                    timestamp
                )
            )
        }
        this.redraw()
    }
    onFrameMove(x: int, y: int): void {
        if (this.isDisposed) return
        this.window.onFrameMove(x, y)
    }
    onDrop(paths: string[], x: int, y: int): void {
        if (this.isDisposed) return
        // Handle native OS-level drop (files/text dragged from desktop)
        console.log(`[Window.onDrop] received ${paths.length} paths at (${x}, ${y})`)
        // Notify global drop handler first (for app-level handling)
        const handler = this.globalDropHandler
        if (handler !== undefined && paths.length > 0) {
            handler(paths)
        }
        if (paths.length > 0) {
            const pathValues: object[] = []
            for (let i = 0; i < paths.length; i++) {
                console.log(`[Window.onDrop] path[${i}]: ${paths[i]}`)
                pathValues.push(paths[i])
            }
            this.pointerHandler.dropData = new DropData<object>(DataType.Path, pathValues)
            const dropEvent = new PointerEvent(
                x, y, x, y, 0, 0,
                PointerEventType.Drop,
                MouseEventButton.ButtonLeft,
                getTimestamp(),
                this.currentModifiers
            )
            this.pointerHandler.onPointerEvent(dropEvent)
        }
        this.redraw()
    }
    onDraw(canvas: Canvas): boolean {
        if (this.isDisposed) return false
        const appError = this.app.renderError.value
        if (appError !== undefined) {
            // Clear "crash screen" instead of a black frame when the UI compute
            // threw — makes render-loop failures visible on device.
            const paint = Paint.make()
            paint.color = (0xff1a1a24).toInt()
            canvas.drawRect(0, 0, this.width.toFloat(), this.height.toFloat(), paint)
            const font = Font.makeDefault()
            font.size = 28
            paint.color = (0xffff5555).toInt()
            canvas.drawString("UI crashed", 24, 48, font, paint)
            paint.color = (0xffffffff).toInt()
            canvas.drawString(appError, 24, 96, font, paint)
            return true
        }
        if (this.shouldDrawFrame()) {
            RuntimeProfiler.instance?.frame(getTimestamp().toDouble())
            this.view.layoutPhase(this.width, this.height)
            const drawn = this.view.drawPhase(canvas)
            this.maybeDrawComponentDebugInfo(
                canvas,
                this.window.layersData.topComponentForDebugging
            )
            maybeDrawStats(canvas)
            return drawn
        }
        return false
    }

    // A pending capture must draw so it resolves from a full vector picture
    // instead of the retained-surface readback (which has none). Gating on the
    // capture queue — not on headless mode itself — keeps idle headless loops
    // from re-recording the whole tree on every wake/poll with zero damage:
    // every capture path has already called needRedraw() by the time the loop
    // runs, so this term only ever adds the capture case.
    private shouldDrawFrame(): boolean {
        return this.redrawer.hasPendingCapture()
            || this.view.hasDamagedRegions
            || this.redrawer.needDraw
            || uiInspectorEnabled()
            || RuntimeProfiler.enabled()
    }

    frameDamage(): DamageInfo | undefined {
        if (this.isDisposed) return undefined
        return this.view.frameDamage()
    }

    /**
     * True when this window has pending render work: queued damage regions, a
     * redraw request (which also covers pending frame captures), or a live
     * inspector/profiler overlay. Mirrors the gate in onDraw() so the headless
     * loop can block instead of re-rendering an unchanged frame.
     */
    needsRender(): boolean {
        return this.view.hasDamagedRegions || this.redrawer.needDraw
            || uiInspectorEnabled() || RuntimeProfiler.enabled()
    }

    private maybeDrawComponentDebugInfo(
        canvas: Canvas,
        node: ComponentNode | undefined,
        itsChildren?: boolean
    ) {
        if (node !== undefined && uiInspectorEnabled()) {
            const flag  = ActionFlags.getWithData("Show UI Inspector")

            // @SuppressWarnings("implicit-truthiness")
            if (flag?.data && !itsChildren) {
                // @SuppressWarnings("redundant-non-null-assertion")
                const drawLayerChildren = getOrCreateData<Ref<boolean>>("drawLayerChildren", flag!, () => Ref.create(false)).get()
                if (drawLayerChildren) {
                    return
                }

                // @SuppressWarnings("redundant-non-null-assertion")
                const flagData = getOrCreateData<ComponentFlagData>("component", flag!, () => new ComponentFlagData())

                const topComponent = node

                if (flagData.topComponent !== undefined && flagData.topComponent !== topComponent) {
                    flagData.reset()
                }
                if (!flagData.active) {
                    flagData.currentComponent = node
                    flagData.topComponent = topComponent
                }
                node = flagData.currentComponent!
            }

            this.drawComponent(node, canvas, Color.rgb(153, 255, 153), itsChildren !== true)

            // @SuppressWarnings("implicit-truthiness")
            if (flag?.data) {
                // @SuppressWarnings("redundant-non-null-assertion")
                let useChildrenOption = getOrCreateData<Ref<boolean>>("drawChildren", flag!, () => Ref.create(false)).get()
                if (useChildrenOption) {
                    for (const child of node.components) {
                        this.maybeDrawComponentDebugInfo(canvas, child, true)
                    }
                }
            }
        }
    }

    private drawComponent(
        node: ComponentNode,
        canvas: Canvas,
        color: Color = Color.rgb(255, 255, 0),
        useDebugInfo: boolean = false
    ) {
        const left: float = node.globalX
        const top: float = node.globalY
        const right: float = left + node.width
        const bottom: float = top + node.height

        const strokePaint = Paint.make()
        strokePaint.mode = PaintMode.STROKE
        strokePaint.color = color.value
        strokePaint.strokeWidth = 4
        canvas.drawRect(
            left + 1,
            top + 1,
            right - 2,
            bottom - 2,
            strokePaint
        )

        if (useDebugInfo) {
            let hoverPaint = Paint.make()
            hoverPaint.color = Color.White.withOpacity(0.3f).value
            let localX: float = left - (node.parentComponent ? node.parentComponent!.globalX : 0f)
            let localY: float = top - (node.parentComponent ? node.parentComponent!.globalY : 0f)
            canvas.drawRect(left, top, right, bottom, hoverPaint)
            strokePaint.mode = PaintMode.STROKE
            strokePaint.color = color.value
            strokePaint.strokeWidth = 4
            canvas.drawRect(
                left + 1,
                top + 1,
                right - 2,
                bottom - 2,
                strokePaint
            )

            const wPercentInfo = isNaN(node.style.widthPercent)
                ? ""
                : ` ${node.style.widthPercent}%`
            const hPercentInfo = isNaN(node.style.heightPercent)
                ? ""
                : ` ${node.style.heightPercent}%`
            let contentOffset: string = node.layout instanceof FlowLayoutImpl
                    // @SuppressWarnings("implicit-truthiness")
                    ? (node.layout as FlowLayoutImpl).adapter
                        ? `\ncontentOffset: ${(node.layout as FlowLayoutImpl).adapter!.contentOffset}`
                        :''
                    : ''
            let debugInfo =
                `${className(node)}` +
                `\nparent: ${className(node.parent)}` +
                `\nchildren count: ${node.components.length}` +
                `\nglobalX/Y: ${left} / ${top}` +
                `\nlocalX/Y: ${localX} / ${localY}` +
                `\nwidth/height: ${node.boxWidth} / ${node.boxHeight}` +
                `\nwidth/height policy: ${SizePolicy[node.style.widthPolicy]
                }${wPercentInfo} / ${SizePolicy[node.style.heightPolicy]
                }${hPercentInfo}` +
                `\naligH: ${HorizontalAlignment[node.style.horizontalAlignment]}` +
                `\naligV: ${VerticalAlignment[node.style.verticalAlignment]}` +
                `\npadding: ${node.style.padding.toString()}` +
                `\nlayout: ${className(node.layout)}` +
                contentOffset +
                `\ncolor: ${node.style.color.toString()}`
                // @SuppressWarnings("implicit-truthiness")
                + (node.style.zIndex ? `\nz-index: ${node.style.zIndex}` : "")

            const extraInfo = node.debugInfo()
            if (extraInfo) {
                extraInfo.forEach((value: string, key: string) => {
                    debugInfo += `\n${key}: ${value}`
                })
            }

            let textStyle = TextStyle.make()
            textStyle.color = 0xff000000.toInt()
            textStyle.setFontFamilies(Platform.defaultFontFamilies)
            textStyle.fontSize = 12f

            let paragraph = ParagraphBuilder.make(
                ParagraphStyle.make(),
                FontLoader.fontCollection
            )
                .pushStyle(textStyle)
                .addText(debugInfo)
                .popStyle()
                .build()
            paragraph.layout(Infinity.toFloat())
            let rect = this.makeDebugInfoRect(
                paragraph.longestLine,
                paragraph.height,
                node
            )

            let sPaint = Paint.make()
            sPaint.color = Color.White.withAlpha(180).value

            canvas.drawRect(
                rect.left,
                rect.top,
                rect.right,
                rect.bottom,
                sPaint
            )
            paragraph.paint(canvas, rect.left + 10, rect.top + 10)
        }
    }

    private makeDebugInfoRect(
        width: float,
        height: float,
        node: ComponentNode
    ): Rectangle {
        let rect = Rectangle.makeXYWH(
            node.globalX,
            node.globalY + node.boxHeight,
            width + 20,
            height + 20
        )
        const screenWidth = this.width
        const screenHeight = this.height
        // @SuppressWarnings("mixed-numeric-comparison")
        if (rect.bottom > screenHeight) {
            rect = rect.offsetXY(0, screenHeight.toFloat() - rect.bottom)
        }
        if (rect.top < 0) {
            rect = rect.offsetXY(Math.abs(rect.top), 0)
        }
        // @SuppressWarnings("mixed-numeric-comparison")
        if (rect.right > screenWidth) {
            rect = rect.offsetXY(screenWidth.toFloat() - rect.right, 0)
        }
        if (rect.left < 0) {
            rect = rect.offsetXY(Math.abs(rect.left), 0)
        }
        return rect
    }

    onFrameEvent(event: int): void {
        if (this.isDisposed) return

        // Host memory-pressure reports: the host platform (OHOS ability, Android
        // activity, iOS app delegate) reaches the app through this channel, and
        // caches react by trimming (see MemoryPressure). No host sends them yet —
        // the desktop RSS watchdog is what currently drives MemoryPressure.
        if (event == FrameEventKind.LowMemory.valueOf()) {
            MemoryPressure.notify(MemoryLevel.Low, "host event")
        }
        if (event == FrameEventKind.CriticalMemory.valueOf()) {
            MemoryPressure.notify(MemoryLevel.Critical, "host event")
        }
        if (event == FrameEventKind.Close.valueOf()) {
            console.log("[WindowDrawer] on Close window")
            this.isDisposed = true
            this.window.options.onCloseRequest?.()
            this.redrawer.dispose()
            this.redrawer.closeFrame()
            this.app.removeWindow(this.window)
        }
        if (event == FrameEventKind.Focus.valueOf()) {
            this.window.options.onFocusGain?.()
        }
        if (event == FrameEventKind.Unfocus.valueOf()) {
            this.window.options.onFocusLost?.()
            this.window.invokeFocusLostObservers()
        }
        if (event == FrameEventKind.Maximize.valueOf()) {
            this.window.state.onModeChanged(WindowMode.Maximized)
        }
        if (event == FrameEventKind.Minimize.valueOf()) {
            this.window.state.onModeChanged(WindowMode.Minimized)
        }
        if (event == FrameEventKind.Fullscreen.valueOf()) {
            this.window.state.onModeChanged(WindowMode.Fullscreen)
        }
        if (event == FrameEventKind.Restore.valueOf()) {
            this.window.state.onModeChanged(WindowMode.Floating)
        }
    }

    // Inject a synthetic click at the given coordinates
    injectClick(x: int, y: int): void {
        console.log(`[WindowDrawer] injectClick at (${x}, ${y})`)
        // Send Down event
        this.pointerHandler.onPointerEvent(new PointerEvent(
            x, y, x, y, 0, 0,
            PointerEventType.Down,
            MouseEventButton.ButtonLeft,
            getTimestamp(),
            this.currentModifiers
        ))
        // Send Up event (will trigger click in PointerEventHandler)
        this.pointerHandler.onPointerEvent(new PointerEvent(
            x, y, x, y, 0, 0,
            PointerEventType.Up,
            MouseEventButton.ButtonLeft,
            getTimestamp(),
            this.currentModifiers
        ))
        this.redraw()
    }

    injectKey(key: int, modifiers: int, isPressed: int): void {
        this.onKey(key, modifiers, isPressed)
        this.redraw()
    }

    injectText(text: string): void {
        this.onText(text)
        this.redraw()
    }

    injectScroll(x: int, y: int, deltaX: int, deltaY: int): void {
        this.onScroll(x, y, deltaX, deltaY)
        this.redraw()
    }

    injectMove(x: int, y: int): void {
        this.onMove(1, [x], [y])
        this.redraw()
    }

    injectFrameMove(x: int, y: int): void {
        this.onFrameMove(x, y)
        this.redraw()
    }

    width: int = 0
    height: int = 0
}

export class WindowFocusable extends ComponentNode implements FocusManager {
    // @SuppressWarnings("late-initialization")
    componentHandler!: FocusEventHandler
    layersData: LayersDataStorage = new LayersDataStorage()

    constructor(type: int) {
        super(type)
        this.componentHandler = new FocusEventHandler(this.layersData)
    }
    setFocusedComponent(component: ComponentNode, relatedFocusable?: Focusable): boolean {
        const result = this.componentHandler.focusComponent(component)
        if (result) {
            this.layersData.focusedFocusable = relatedFocusable ?? this.findFocused()
        }
        return result
    }
    getFocusedComponent(): ComponentNode | undefined {
        return this.layersData.focusedComponent
    }
    getFocusedFocusable(): Focusable | undefined {
        return this.layersData.focusedFocusable ?? this.layersData.topFocusable
    }
    findFocused(): Focusable | undefined {
        return this.layersData.topFocusable?.findFocused() ?? this.layersData.topFocusable
    }
    resetFocus(): void {
        this.componentHandler.resetFocus()
    }
    root(): ComponentNode {
        return this
    }
}

export class WindowNode extends WindowFocusable implements WindowContext {
    // protected application!: AppImpl
    public options: WindowStyle = new WindowStyle()
    // Composable focus-loss observers (see the WindowContext interface); setFocusHandlers
    // stays a single replacement slot, these compose.
    private focusLostObservers: (() => void)[] = []
    readonly state: AppWindowStateImpl = new AppWindowStateImpl()
    windowX: int = 0
    windowY: int = 0

    // redrawer!: Redrawer
    // @SuppressWarnings("late-initialization")
    windowDrawer!: WindowDrawer

    get redrawer(): Redrawer {
        return this.windowDrawer.redrawer
    }

    set redrawer(newRedrawer: Redrawer) {
        this.windowDrawer.redrawer = newRedrawer
    }

    constructor(title?: string) {
        super(ComponentType.WindowNode * ComponentType.ComponentNode)
        if (title !== undefined && title.length > 0) {
            this.options.title = title
        }
    }

    override revalidateStyle(): void {
        super.revalidateStyle()
        // @SuppressWarnings("implicit-truthiness")
        if (this.hierarchyDirty && this.layersData.view) {
            this.layersData.view.layersDirty = true
        }
        // TODO: Implement geometryDirty handling for focus management with modal layers
    }

    changeFrameTitle(title: string): void {
    }

    changeFrameVisibility(value: boolean): void {
    }

    focusFrame(): void {
        this.redrawer.requestFocus()
    }

    getSemanticDrawer(): SemanticDrawer {
        return this.windowDrawer.getSemanticDrawer()
    }

    setGlobalDropHandler(handler?: (paths: string[]) => void): void {
        this.windowDrawer.globalDropHandler = handler
    }

    setFocusHandlers(onFocusGain?: () => void, onFocusLost?: () => void): void {
        this.options.onFocusGain = onFocusGain
        this.options.onFocusLost = onFocusLost
    }

    addFocusLostObserver(observer: () => void): void {
        this.focusLostObservers.push(observer)
    }

    removeFocusLostObserver(observer: () => void): void {
        const remaining: (() => void)[] = []
        for (let i: int = 0; i < this.focusLostObservers.length; i++) {
            if (this.focusLostObservers[i] !== observer) {
                remaining.push(this.focusLostObservers[i])
            }
        }
        this.focusLostObservers = remaining
    }

    invokeFocusLostObservers(): void {
        const observers = this.focusLostObservers
        for (let i: int = 0; i < observers.length; i++) {
            observers[i]()
        }
    }

    attachToApplication(application: AppImpl): void {
        // this.application = application
        // this.windowDrawer = new WindowDrawer(application, this, this.layersData)
        application.initAppWindow(this)
        this.state.attachRedrawer(this.redrawer)
        this.resetFocus()
    }

    applyOptions(options: WindowOptions): void {
        if (options.id !== undefined) this.options.id = options.id
        const recordSize = this.options.size.copy()
        this.options.width = options.width
        this.options.height = options.height.toInt()
        if (!recordSize.equals(this.options.size)) {
            this.resizeFrame(this.options.width, this.options.height)
        }

        const recordPosition = this.options.position ? this.options.position!.copy() : undefined
        if (options.x !== undefined) this.options.x = options.x
        else if (options.position !== undefined) this.options.x = options.position!.x.toInt()
        if (options.y !== undefined) this.options.y = options.y
        else if (options.position !== undefined) this.options.y = options.position!.y.toInt()
        // @SuppressWarnings("implicit-truthiness")
        if (recordPosition !== this.options.position && this.options.position) {
            if (recordPosition) {
                if (!recordPosition.equals(this.options.position!)) {
                    this.moveFrame(this.options.x!, this.options.y!)
                }
            } else {
                this.moveFrame(this.options.x!, this.options.y!)
            }
        }

        if (options.onFocusGain != undefined) this.options.onFocusGain = options.onFocusGain
        if (options.onFocusLost != undefined) this.options.onFocusLost = options.onFocusLost
        if (options.onCloseRequest != undefined) this.options.onCloseRequest = options.onCloseRequest
        if (options.onKeyDown != undefined) this.options.onKeyDown = options.onKeyDown
        // The monitor sticks to the window (not just to the mode change that
        // followed it), so a later toggle back to fullscreen — from the F key,
        // say — returns to the same screen.
        if (options.monitor != undefined) this.options.monitor = options.monitor
        if (options.mode != undefined && options.mode != this.state.mode.value) {
            this.options.mode = options.mode
            this.requestWindowMode(options.mode!, options.monitor)
        }

        if (options.title != undefined) {
            this.options.title = options.title!
            this.changeFrameTitle(options.title!)
        }
    }
    moveFrame(x: int, y: int): void {
        this.windowX = x
        this.windowY = y
        this.redrawer.requestMove(x, y)
    }
    onFrameMove(x: int, y: int): void {
        this.windowX = x
        this.windowY = y
    }

    /**
     * Start interactive window move via native platform protocol.
     * Display server-agnostic - the native layer handles platform differences:
     * - On Wayland: uses xdg_toplevel_move for smooth compositor-managed dragging
     * - On X11: uses window manager for title bar drag or fallback positioning
     * - On other platforms: logs unsupported message
     */
    startInteractiveMove(): void {
        console.log(`[WindowNode] startInteractiveMove called`)
        this.redrawer.requestInteractiveMove()
    }
    resizeFrame(width: int, height: int): void {
        console.log(`[WindowNode] resizeFrame request: ${width}x${height}`)
        this.redrawer.requestResize(width, height)
    }

    /**
     * Request a window mode change (fullscreen / maximized / minimized / floating).
     * The observable `state.mode` updates when the platform reports the
     * resulting change back as a frame event; on some platforms the request
     * is asynchronous.
     *
     * `monitor` selects the screen a fullscreen request targets — a
     * [WindowMonitor] value, or any 0-based monitor index. Omitted, the
     * window's own `options.monitor` applies (itself defaulting to
     * [WindowMonitor.Auto]).
     */
    requestWindowMode(mode: WindowMode, monitor?: int): void {
        const target = monitor ?? this.options.monitor
        this.redrawer.requestMode(mode.valueOf(), target ?? WindowMonitor.Auto.valueOf())
    }

    /**
     * Force execution of the next frame and return data as is.
     */
    nextFrameData(timeMillis: long): Promise<FrameData | undefined> {
        return this.redrawer.nextFrameData(timeMillis.toDouble())
    }

    /**
     * Request frame data asynchronously.
     */
    requestFrame(): Promise<FrameData | undefined> {
        return this.redrawer.nextFrameData(getTimestamp().toDouble())
    }
}

function className(object?: Object): string {
    // @SuppressWarnings("implicit-truthiness")
    return object ? Type.of(object).getName() : 'null'
}
