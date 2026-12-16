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

import { memo } from 'arkui.incremental.runtime.annotations'
import { Redrawer, NativeRenderer, Platform, OS, Clipboard } from "arktsx.graphics"
import { pointer } from '@koalaui/interop'
import { DirectContext } from 'arktsx.graphics'
import { MutableState, contextLocalValue, findNamedState, mutableState } from "arkui.incremental.runtime"
import { InternalNamedStates } from "../utils/names"
// import { KeyboardProvider, KeyboardType } from "../keyboard/Keyboard"
import { Color } from "../graphics/color"
import { Column } from "../layout/flow"
import { Alignment } from "../layout/alignment"
import { Container } from "../layout/box"
import { AppImpl } from "./application"
import { Size, size } from "../layout/size"
import { WindowMode, WindowMonitor, WindowNode } from "./window"

/**
 * View of the current window's state.
 */
export interface AppWindowState {
    mode: MutableState<WindowMode>
    /**
     * Frame's x position.
     */
    x: MutableState<int>
    /**
     * Frame's y position.
     */
    y: MutableState<int>
    /**
     * Frame's width.
     */
    width: MutableState<int>
    /**
     * Frame's height.
     */
    height: MutableState<int>
    /**
     * Window's rotation.
     */
    rotation: MutableState<int>
    /**
     * Window's scale.
     */
    scale: MutableState<int>
    /**
     * Current hardware accelerated context of the window.
     */
    readonly directContext: DirectContext | undefined
    /**
     * Current native window pointer.
     */
    readonly nativeWindow: pointer | undefined
    /**
     * Native redrawer peer pointer (RedrawerPeerBase*).
     */
    readonly peerPointer: pointer
    /**
     * Native window/frame handle pointer.
     */
    readonly framePointer: pointer
    /**
     * Show or hide software keyboard.
     *
     * @param show - shall the keyboard be visible
     */
    keyboard(show: boolean): void
    /**
     * Forcibly commit text input and notify native platform to clear back buffer.
     */
    commitInput(): void
    /**
    * Get system clipboard for copy and paste.
    */
    readonly clipboard: Clipboard
    /**
     * Register native event source.
     */
    addNativeEventSource(generator: NativeRenderer, callback: () => void): void
    /**
     * Remove native event source.
     */
    removeNativeEventSource(generator: NativeRenderer): void
    /**
     * Called by system when resize happens.
     */
    onSizeChanged(width: number, height: number): void
    /**
     * Called by system when scale change happens.
     */
    onScaleChanged(scale: number): void
    /**
     * Called by system when window position change happens.
     */
    onPositionChanged(x: number, y: number): void
    /**
     * Called by system when window mode change happens.
     */
    onModeChanged(mode: WindowMode): void
    /**
     * Request a window mode change (fullscreen / maximized / minimized / floating).
     * The mode becomes observable via onModeChanged when the platform applies it.
     * `monitor` selects the screen a fullscreen request targets — see
     * [WindowNode.requestWindowMode].
     */
    requestWindowMode(mode: WindowMode, monitor?: int): void
}


const windowStateByRedrawerMap = new Map<Redrawer, AppWindowState>()

/**
 * Get a window state by its redrawer.
 *
 * @param redrawer
 */
 export function windowStateByRedrawer(redrawer: Redrawer): AppWindowState {
    return windowStateByRedrawerMap.get(redrawer)!
}

export class AppWindowStateImpl implements AppWindowState {
    mode: MutableState<WindowMode> = mutableState<WindowMode>(WindowMode.Floating)
    x: MutableState<int> = mutableState<int>(0)
    y: MutableState<int> = mutableState<int>(0)
    width: MutableState<int> = mutableState<int>(0)
    height: MutableState<int> = mutableState<int>(0)
    rotation: MutableState<int> = mutableState<int>(0)
    scale: MutableState<int> = mutableState<int>(0)
    // @SuppressWarnings("late-initialization")
    private redrawer!: Redrawer
    constructor() {}
    attachRedrawer(redrawer: Redrawer): void {
        this.redrawer = redrawer
        this.onSizeChanged(redrawer.width, redrawer.height)
    }
    onSizeChanged(width: number, height: number): void {
        this.width.value = width.toInt()
        this.height.value = height.toInt()
    }
    onScaleChanged(scale: number): void {
        this.scale.value = scale.toInt()
    }
    onPositionChanged(x: number, y: number): void {
        this.x.value = x.toInt()
        this.y.value = y.toInt()
    }
    onModeChanged(mode: WindowMode): void {
        this.mode.value = mode
    }
    requestWindowMode(mode: WindowMode, monitor?: int): void {
        this.redrawer.requestMode(mode.valueOf(), monitor ?? WindowMonitor.Auto.valueOf())
    }
    get directContext(): DirectContext | undefined {
        return this.redrawer.directContext()
    }
    get nativeWindow(): pointer | undefined {
        return undefined //this.redrawer.nativeWindow()
    }
    get peerPointer(): pointer {
        return this.redrawer.peerPointer()
    }
    get framePointer(): pointer {
        return this.redrawer.framePointer()
    }
    keyboard(show: boolean): void {
        this.redrawer.softKeyboard(show)
    }
    commitInput(): void {
        this.redrawer.commitInput()
    }
    get clipboard(): Clipboard {
        return this.redrawer.clipboard
    }
    addNativeEventSource(generator: NativeRenderer, callback: () => void): void {
        // TODO: soft keyboard
    }
    /**
     * Remove native event source.
     */
    removeNativeEventSource(generator: NativeRenderer): void {
    }
}

/**
 * Get a reference to any window state.
 */
export function anyWindowState(): AppWindowState|undefined {
   const state = findNamedState<AppImpl>(InternalNamedStates.APPLICATION)
   // @SuppressWarnings("implicit-truthiness")
   return state ? state.value.firstWindow()?.state as AppWindowState : undefined
}

/**
 * Scale of some window.
 *
 * @returns scale of some visible window, or 1
 */
export function anyWindowScale(): number {
    const state = anyWindowState()
    return state?.scale.value ?? 1
}

/**
 * Get a reference to system clipboard state.
 */
export function systemClipboard(): Clipboard {
    const state = anyWindowState()
    return state!.clipboard
}

/**
 * Get a reference to the current window state.
 *
 */
@memo
export function CurrentWindow(): AppWindowState {
    return contextLocalValue<WindowNode>(InternalNamedStates.CURRENT_WINDOW).state
}

/**
 * Current window on screen X coordinate.
 *
 * */
@memo
export function CurrentWindowX(): number {
    return CurrentWindow().x.value
}
/**
 * Current window on screen Y coordinate.
 *
 * */
@memo
export function CurrentWindowY(): number {
    return CurrentWindow().y.value
}
/**
 * Current window width.
 *
 */
@memo
export function CurrentWindowWidth(): number {
    return CurrentWindow().width.value
}
/**
 * Current window height.
 *
 * */
@memo
export function CurrentWindowHeight(): number {
    return CurrentWindow().height.value
}

/**
 * Current window size.
 *
 * */
@memo
export function CurrentWindowSize(): Size {
    const window = CurrentWindow()
    return size(window.width.value, window.height.value)
}

/**
 * If we're currently in portrait mode, where window height is bigger than width.
 *
 * */
@memo
export function CurrentWindowPortrait(): boolean {
    return CurrentWindowHeight() > CurrentWindowWidth()
}

/**
 * Utility function to skip safe area on mobile.
 *
 * @param color color for safe area skip zones
 * @param content UI function of actual content
 */
@memo
export function SafeAreaSkip(
    color: Color, // Color.White
    @memo
    content: () => void
): void {
    Column({
        contentAlignment: Alignment.StartCenter,
    }, () => {
        if (Platform.os == OS.Android) {
            // Hack to skip safe area.
            Container({
                color: color,
                height: 30,
            })
        }
        content()
    })
}
