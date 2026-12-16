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

import { Coroutine } from "arkruntime";

import { pointer } from '@koalaui/interop'
import { memo, memo_skip } from 'arkui.incremental.runtime.annotations'
import {
    ComputableState,
    MutableState,
    RuntimeProfiler,
    callScheduledCallbacks,
    contextLocalValue,
    createAnimationTimer,
    getCurrentStateManager,
    getNamedValue,
    initCurrentStateManager,
    memoRoot,
    rememberDisposable,
    setCurrentStateManager,
    updateStateManager,
    mutableState,
} from 'arkui.incremental.runtime'

import {
    CoreRedrawer,
    FrameFlag_NoVisible,
    FrameFlag_Headless,
    FrameFlag_NoDecorations,
    FrameFlag_Transparent,
    FrameFlag_NoResize,
    getTimestamp,
    Data,
    FrameData,
    Key,
    KeyboardEvent,
    KeyboardModifiers,
    keyboardModifiers,
    Platform,
    OS,
} from "arktsx.graphics"

import { systemClipboard } from "./appWindow"
import { Reader, ensureDirSync, Dispatcher, PipeWaiter, usleep, DispatcherOwner, WakeupHub, DirectBuffer } from "arktsx.io"
import { Process } from "arktsx.io"
import { provideForeignContext } from "arktsx.utils"
import { UIWaiter } from "./ui-waiter"

import {
    ApplicationContext,
    GraspMessageListener,
} from "../components/style"

import {
    GraspAdaptor,
    GraspCommandHandler,
    ComponentHierarchyDumper,
    parseGraspProxyString
} from "../grasp"

import {
    FrameTimingObserver,
    PerfSnapshot,
} from "../perf"

import {
    STFAdaptor,
    STFCommandHandler
} from "./stf-adaptor"

import {
    EmptyDrawer,
} from "../render/drawer"

import {
    Window,
    WindowMode,
    WindowMonitor,
    WindowNode,
    WindowDrawer
} from "../window"

import {
    ScrollableColumn,
    SizePolicy
} from "../layout"

import {
    Text
} from "../components/text"

import {
    ComponentNode,
    UseComponentInfo
} from "../components/component"

import {
    ComponentType
} from "../components/types"
import { InternalNamedStates } from "../utils/names"
import { withSystemTheme, setSystemTheme, OhosThemeLight } from "../theme/theme"
import { HttpClient } from "arktsx.http-client"
import { Haptics } from "arktsx.haptics"
import { Libc } from "arktsx.libc"
import { PersistentStorage, ResourceManager } from "../utils"
import { HapticCenter } from "../haptics/hapticCenter"
import { DataLoader } from "../utils/loader"
import { sleep } from "../utils/sleep"
import { Color } from "../graphics"
import { ActionFlag, ActionFlags, KeyboardShortcutOptions } from "./actionFlags"
import { uiInspectorShow } from "../utils/uiInspector"

/**
 * Headless pacing for a continuously-dirty loop: one 60 Hz interval in ms.
 * Headless has no vsync to throttle a loop that always has render work
 * (inspector/profiler overlay, capture churn), so the loop waits this long
 * between such frames (see waitIdleIfNeeded).
 */
const HEADLESS_FRAME_INTERVAL_MS: int = 17

/**
 * Headless idle poll: when the headless loop has no render work it blocks on a
 * wakeable pipe (registered with the dispatcher hub, so streaming I/O, timers
 * and grasp commands wake it promptly — see waitIdleIfNeeded). This is
 * the fallback poll interval when nothing wakes the pipe: long enough for
 * near-zero idle CPU, short enough to notice exit requests and missed wakeups.
 */
const HEADLESS_IDLE_POLL_MS: int = 1000

/**
 * Windowed idle poll (microseconds): when a windowed sync loop has no render
 * work it blocks in checkEvents → glfwWaitEventsTimeout for this long instead of
 * free-running. glfwWaitEventsTimeout wakes immediately on window events
 * (input/resize/focus), so input latency is unaffected; the timeout is what
 * bounds streaming/redraw latency to one 60 Hz frame. 16667 µs = 16.67 ms.
 */
const WINDOWED_IDLE_POLL_US: int = 16667

@memo
export function AmbientContext(): ApplicationContext {
    return contextLocalValue<AppImpl>(InternalNamedStates.APPLICATION)
}

// Register a grasp message listener with automatic cleanup on unmount.
// Call inside a builder lambda (e.g. Column, Row). The handler receives
// arbitrary JSON data sent via `grasp json` and can return an optional
// JsonElement response.
@memo
export function OnGrasp(
    @memo_skip handler: GraspMessageListener
): void {
    const context = AmbientContext()
    rememberDisposable(
        (): GraspMessageListener => {
            context.addGraspMessageListener(handler)
            return handler
        },
        (h: GraspMessageListener | undefined): void => {
            if (h !== undefined) {
                context.removeGraspMessageListener(h)
            }
        }
    )
}

export type UrlProvider = string | ((app: ApplicationContext) => string | undefined)

/*
Configuration passed to [RunApplication] or returned by [UserView.getOptions].

Controls window properties (title, size, resizable), app identity
(bundleName, appId), debug mode, headless mode, and lifecycle callbacks.

```ets
RunApplication(MyApp, {
  appTitle: "My App",
  frameWidth: 800,
  frameHeight: 600,
  resizable: true,
  onInitApp: (ctx) => { console.log("app started") },
  graspUrl: getGraspProxyEnv(),
})
```

See also: [RunApplication], [UserView], [ApplicationContext]
*/
export interface ApplicationOptions {
    // @SuppressWarnings("optional-interface-property")
    appTitle?: string
    // @SuppressWarnings("optional-interface-property")
    bundleName?: string
    // @SuppressWarnings("optional-interface-property")
    frameWidth?: int
    // @SuppressWarnings("optional-interface-property")
    frameHeight?: int
    // @SuppressWarnings("optional-interface-property")
    graspUrl?: UrlProvider
    // @SuppressWarnings("optional-interface-property")
    stfUrl?: UrlProvider
    // @SuppressWarnings("optional-interface-property")
    headless?: boolean
    // @SuppressWarnings("optional-interface-property")
    enableDebug?: boolean
    /**
     * Enable the incremental-runtime profiler (invalidations, builds, draws,
     * measures/layouts) so get_perf / getPerfSnapshot report them. Frame
     * timing (FPS, phase times, jank, RSS) is always recorded regardless.
     */
    // @SuppressWarnings("optional-interface-property")
    perf?: boolean
    // @SuppressWarnings("optional-interface-property")
    undecorated?: boolean
    // @SuppressWarnings("optional-interface-property")
    transparent?: boolean
    // @SuppressWarnings("optional-interface-property")
    resizable?: boolean
    // @SuppressWarnings("optional-interface-property")
    iconData?: DirectBuffer
    // @SuppressWarnings("optional-interface-property")
    iconWidth?: int
    // @SuppressWarnings("optional-interface-property")
    iconHeight?: int
    // @SuppressWarnings("optional-interface-property")
    appId?: string

    // @SuppressWarnings("optional-interface-property")
    maxIterations?: int

    /**
     * The application/system font scale (accessibility text-size multiplier).
     *
     * Defaults to 1.0 (identity) so text renders at its declared size on every
     * platform. Platform launchers (OHOS/Android/iOS) may set this to the
     * system font scale; text styles can clamp it per-component via
     * `fontScaleMode`/`minFontScale`/`maxFontScale`.
     */
    // @SuppressWarnings("optional-interface-property")
    fontScale?: number

    /**
     * User-provided init callback to invoke once
     * right after the application is fully initialized.
     * Errors thrown from it are caught and logged
     * so that they do **not** crash the application.
     *
     * @param app - the application context
     */
    // @SuppressWarnings("optional-interface-property")
    onInitApp?: (app: ApplicationContext, control: ApplicationControl) => void

    /**
     * Initial window mode (e.g. WindowMode.Fullscreen to start in fullscreen mode).
     * Requested right after the window is created.
     */
    // @SuppressWarnings("optional-interface-property")
    windowMode?: WindowMode

    /**
     * Monitor the initial [windowMode]'s fullscreen targets — a
     * [WindowMonitor] value (e.g. WindowMonitor.Secondary for a billboard deck
     * shown on a second screen). Defaults to [WindowMonitor.Auto].
     */
    // @SuppressWarnings("optional-interface-property")
    monitor?: int

    /**
     * App-global key handler. Attached to the window node — the default
     * focus target — so it sees keyboard input regardless of inner focus.
     */
    // @SuppressWarnings("optional-interface-property")
    onKeyDown?: (event: KeyboardEvent) => void

    /**
     * User-provided cleanup callback to invoke once
     * just before the application disposes its resources.
     * Errors thrown from it are caught and logged
     * so that they do **not** crash the application.
     *
     * @param app - the application context (still valid at call time)
     */
    // @SuppressWarnings("optional-interface-property")
    onDeinitApp?: (app: ApplicationContext) => void

    /**
     * Pre-configured HapticCenter instance for application-wide haptic feedback.
     * When not provided, a default HapticCenter is created lazily on first access
     * via getHapticCenter() (iff the platform supports haptics).
     * Set to undefined explicitly to disable haptics entirely.
     */
    // @SuppressWarnings("optional-interface-property")
    hapticCenter?: HapticCenter | undefined

    /**
     * Handler for arbitrary JSON data sent via the grasp {@code send_json}
     * protocol. Return an optional {@link jsonx.JsonElement} to send a
     * response back to the grasp caller.
     *
     * @param app - the application context
     * @param data - the received JSON payload
     * @returns an optional JSON response, or {@code undefined}
     */
    // @SuppressWarnings("optional-interface-property")
    onGraspMessage?: (app: ApplicationContext, data: jsonx.JsonElement) => jsonx.JsonElement | undefined
}

export class FrameDataReader implements Reader<FrameData> {
    private window: WindowNode;

    constructor(window: WindowNode) {
        this.window = window;
    }

    read(): Promise<FrameData | undefined> {
        return this.window.requestFrame();
    }

    close(): void {
        // No resources to clean up
    }
}

export interface FrameDataOptions {
    // @SuppressWarnings("optional-interface-property")
    windowId?: string
    // @SuppressWarnings("optional-interface-property")
    captureSemantics?: boolean
}

/*
Control handle returned by [RunApplication].

Provides programmatic access to the running application: frame capture,
input injection, clipboard, messaging, lifecycle control, and test mode.

Received via the [ApplicationOptions.onInitApp] callback or from
the promise returned by [RunApplication].

See also: [RunApplication], [ApplicationOptions.onInitApp]
*/
export interface ApplicationControl {
    sendMessage(topic: string, args: Any[]): void;
    addListener(topic: string, handler: (args: Any[]) => void): void;
    getFrameData(windowId?: string): Promise<FrameData | undefined>;
    getFrameDataThen(callback: (data: FrameData | undefined, semantics: string | undefined) => void, options?: FrameDataOptions): void;
    getScreenSemantics(windowId?: string, includeInvisible?: boolean): string | undefined;
    /**
     * Get the root ComponentNode (whole app, or one window when `windowId` is
     * given), for tooling that needs to walk the laid-out tree directly
     * (e.g. the a2ui aesthetics estimator).
     * Must be called on the main rendering thread, at a settled frame.
     */
    getRootComponentNode(windowId?: string): ComponentNode | undefined;
    /**
     * Current perf snapshot (FPS, frame phase times, jank, RSS, cold-start,
     * and incremental-runtime counters when `perf` is enabled). undefined
     * when the frame-timing observer was not created.
     */
    getPerfSnapshot(): PerfSnapshot | undefined;
    /**
     * Toggle the incremental-runtime profiler at runtime (exposed to grasp as
     * the `set_perf` command, params `{enabled: boolean}`) so a live app can
     * be queried for runtime-profiler stats without relaunching with
     * `perf: true`.
     */
    enablePerfProfiler(enabled: boolean): void;
    injectClick(x: int, y: int, window?: int | string): void;
    injectPointer(x: int, y: int, down: int, window?: int | string): void;
    injectKey(key: int, modifiers: int, isPressed: int, window?: int | string): void;
    pressKey(key: int, modifiers?: int, window?: int | string): void;
    pressKeyWithModifiers(key: int, modifiers: int, window?: int | string): void;
    injectText(text: string, window?: int | string): void;
    injectScroll(x: int, y: int, deltaX: int, deltaY: int, window?: int | string): void;
    injectMove(x: int, y: int, window?: int | string): void;
    injectFrameMove(x: int, y: int, window?: int | string): void;
    injectSwipe(x1: int, y1: int, x2: int, y2: int, duration: int, window?: int | string): Promise<void>;
    resizeFrame(width: int, height: int): void;
    resizeWindow(window: int | string, width: int, height: int): void;
    /**
     * Enable or disable test mode. In test mode, the event loop blocks on frameWaiter
     * between iterations and renders synchronously via drawSync(). The harness drives
     * the loop by calling getFrameDataThen() which wakes frameWaiter and registers
     * a callback that fires during prepareDraw().
     * @param enabled - whether test mode is enabled
     */
    setTestMode(enabled: boolean): void;
    /**
     * Copy text to system clipboard.
     */
    copyToClipboard(text: string): Promise<void>;
    /**
     * Get text from system clipboard.
     */
    getClipboardText(): Promise<string>;
    /**
     * Copy image data to system clipboard as base64 data URI.
     */
    copyImageToClipboard(data: Data): Promise<void>;
    /**
     * Request application exit with given exit code.
     * Closes the frame (frees native rendering resources), then requests exit.
     * Must only be called from the main rendering thread — not from Dispatcher callbacks.
     */
    exitApp(code: int): void;
    /**
     * Request application exit without closing the frame.
     * Safe to call from any thread (e.g. Dispatcher callbacks).
     * The main thread's appLoop will close frames during dispose().
     */
    requestExit(): void;
    /**
     * Request a window mode change (e.g. WindowMode.Fullscreen) on one of the
     * app's windows — the first window when `window` is omitted. The new mode
     * becomes observable via the window state once the platform applies it.
     *
     * `monitor` selects the screen a fullscreen request targets — a
     * [WindowMonitor] value, or any 0-based monitor index. Omitted, the
     * window's own monitor option applies (default [WindowMonitor.Auto]).
     */
    requestWindowMode(mode: WindowMode, window?: int | string, monitor?: int): void;
    /**
     * Focus the application's frame (one window when `window` is given, the
     * first window otherwise) so it receives keyboard input without a click.
     */
    focusFrame(window?: int | string): void;
}

export class ControlInterfaceImpl implements ApplicationControl {
    private app: AppImpl;
    private listeners = new Map<string, Array<(args: Any[]) => void>>()

    constructor(app: AppImpl) {
        this.app = app;
    }

    private resolveWindow(window: int | string | undefined): WindowNode {
        if (window === undefined) {
            return this.app.firstWindow()!
        } else if (window instanceof int) {
            const win = this.app.getWindow(window);
            if (!win) throw new Error(`No window available at index ${window}`);
            return win
        // @SuppressWarnings("constant-condition")
        } else if (window instanceof string) {
            const win = this.app.getWindowById(window);
            if (!win) throw new Error(`No window available with id ${window}`);
            return win
        } else {
            throw new Error("Invalid window parameter");
        }
    }

    requestWindowMode(mode: WindowMode, window?: int | string, monitor?: int): void {
        this.resolveWindow(window).requestWindowMode(mode, monitor)
    }

    focusFrame(window?: int | string): void {
        this.resolveWindow(window).focusFrame()
    }

    sendMessage(topic: string, args: Any[]): void {
        const handlers = this.listeners.get(topic)
        if (handlers) {
            for (let i = 0; i < handlers.length; i++) {
                handlers[i](args)
            }
        }
    }

    addListener(topic: string, handler: (args: Any[]) => void): void {
        let listeners = this.listeners.get(topic)
        if (!listeners) {
            listeners = []
            this.listeners.set(topic, listeners)
        }
        listeners.push(handler)
    }

    async getFrameData(windowId?: string): Promise<FrameData | undefined> {
        const win = windowId !== undefined ? this.app.getWindowById(windowId) : this.app.firstWindow();
        if (!win) throw new Error("No window available");
        return await win.redrawer.nextFrameData(getTimestamp().toDouble());
    }

    getFrameDataThen(callback: (data: FrameData | undefined, semantics: string | undefined) => void, options?: FrameDataOptions): void {
        const windowId = options?.windowId
        const captureSemantics = options?.captureSemantics ?? false
        const win = windowId !== undefined ? this.app.getWindowById(windowId) : this.app.firstWindow();
        if (!win) throw new Error("No window available");
        const app = this.app
        win.redrawer.nextFrameDataThen((data: FrameData | undefined) => {
            const semantics = captureSemantics ? app.getScreenSemanticsInternal() : undefined
            callback(data, semantics)
        })
        this.app.wakeupForFrame()
    }

    getScreenSemantics(windowId?: string, includeInvisible: boolean = false): string | undefined {
        return this.app.getScreenSemanticsInternal(includeInvisible);
    }

    getRootComponentNode(windowId?: string): ComponentNode | undefined {
        return this.app.getRootComponentNodeInternal(windowId);
    }

    getPerfSnapshot(): PerfSnapshot | undefined {
        return this.app.getPerfSnapshotInternal();
    }

    enablePerfProfiler(enabled: boolean): void {
        this.app.enablePerfProfilerInternal(enabled);
    }

    injectClick(x: int, y: int, window?: int | string): void {
        this.resolveWindow(window).windowDrawer.injectClick(x, y);
    }

    injectPointer(x: int, y: int, down: int, window?: int | string): void {
        this.resolveWindow(window).windowDrawer.onClick(1, [x], [y], down, 0, 0, 0);
    }

    injectKey(key: int, modifiers: int, isPressed: int, window?: int | string): void {
        this.resolveWindow(window).windowDrawer.injectKey(key, modifiers, isPressed);
    }

    pressKey(key: int, modifiers?: int, window?: int | string): void {
        const mod = modifiers ?? 0;
        const platformKey = this.platformKeyFromEnum(key);
        if (mod !== 0) {
            this.pressKeyWithModifiers(platformKey, mod, window);
        } else {
            // No window guard: injectKey resolves undefined to the main window,
            // same as pressKeyWithModifiers — without this a plain pressKey
            // (no modifiers, no window) silently dropped the key.
            this.injectKey(platformKey, mod, 1, window);
            this.injectKey(platformKey, mod, 0, window);
        }
    }

    private platformKeyFromEnum(key: int): int {
        // Key enum values → GLFW keycodes
        if (key === 48) return 257  // Key.Enter
        if (key === 49) return 256  // Key.Escape
        if (key === 50) return 258  // Key.Tab
        if (key === 51) return 259  // Key.Backspace
        if (key === 84) return 261  // Key.Delete
        return key
    }

    private keyToPlatformCode(key: Key): int {
        switch (key) {
            case Key.LeftShift: return 340;
            case Key.RightShift: return 344;
            case Key.LeftControl: return 341;
            case Key.RightControl: return 345;
            case Key.LeftAlt: return 342;
            case Key.RightAlt: return 346;
            case Key.LeftMeta: return 343;
            case Key.RightMeta: return 347;
            case Key.Enter: return 257;
            case Key.Tab: return 258;
            case Key.Backspace: return 259;
            case Key.Escape: return 256;
            case Key.Delete: return 261;
            default: return key;
        }
    }

    pressKeyWithModifiers(key: int, modifiers: int, window?: int | string): void {
        if ((modifiers & KeyboardModifiers.Control.value.toLong()) != 0) {
            this.injectKey(this.keyToPlatformCode(Key.LeftControl), 0, 1, window);
        }
        if ((modifiers & KeyboardModifiers.Shift.value.toLong()) != 0) {
            this.injectKey(this.keyToPlatformCode(Key.LeftShift), 0, 1, window);
        }
        if ((modifiers & KeyboardModifiers.Alt.value.toLong()) != 0) {
            this.injectKey(this.keyToPlatformCode(Key.LeftAlt), 0, 1, window);
        }
        if ((modifiers & KeyboardModifiers.Meta.value.toLong()) != 0) {
            this.injectKey(this.keyToPlatformCode(Key.LeftMeta), 0, 1, window);
        }
        this.pressKey(key, 0, window);
        if ((modifiers & KeyboardModifiers.Control.value.toLong()) != 0) {
            this.injectKey(this.keyToPlatformCode(Key.LeftControl), 0, 0, window);
        }
        if ((modifiers & KeyboardModifiers.Shift.value.toLong()) != 0) {
            this.injectKey(this.keyToPlatformCode(Key.LeftShift), 0, 0, window);
        }
        if ((modifiers & KeyboardModifiers.Alt.value.toLong()) != 0) {
            this.injectKey(this.keyToPlatformCode(Key.LeftAlt), 0, 0, window);
        }
        if ((modifiers & KeyboardModifiers.Meta.value.toLong()) != 0) {
            this.injectKey(this.keyToPlatformCode(Key.LeftMeta), 0, 0, window);
        }
    }

    injectText(text: string, window?: int | string): void {
        this.resolveWindow(window).windowDrawer.injectText(text);
    }

    injectScroll(x: int, y: int, deltaX: int, deltaY: int, window?: int | string): void {
        this.resolveWindow(window).windowDrawer.injectScroll(x, y, deltaX, deltaY);
    }

    injectMove(x: int, y: int, window?: int | string): void {
        this.resolveWindow(window).windowDrawer.injectMove(x, y);
    }

    injectFrameMove(x: int, y: int, window?: int | string): void {
        this.resolveWindow(window).windowDrawer.injectFrameMove(x, y);
    }

    resizeFrame(width: int, height: int): void {
        for (let i: int = 0; i < this.app.getWindowCount(); i++) {
            const win = this.app.getWindow(i)
            if (win !== undefined) {
                win.resizeFrame(width, height)
            }
        }
    }

    resizeWindow(window: int | string, width: int, height: int): void {
        this.resolveWindow(window).resizeFrame(width, height)
    }

    async injectSwipe(x1: int, y1: int, x2: int, y2: int, duration: int, window?: int | string): Promise<void> {
        if (duration <= 0) {
            this.injectPointer(x1, y1, 1, window)
            this.injectMove(x2, y2, window)
            this.injectPointer(x2, y2, 0, window)
            return
        }
        const stepCount: int = Math.max(2, Math.floor(duration / 20)).toInt()
        const stepDelayMs: int = Math.floor(duration / stepCount).toInt()
        this.injectPointer(x1, y1, 1, window)
        for (let i = 1; i <= stepCount; i++) {
            const progress = i.toDouble() / stepCount.toDouble()
            const currentX = Math.round(x1 + (x2 - x1) * progress).toInt()
            const currentY = Math.round(y1 + (y2 - y1) * progress).toInt()
            this.injectMove(currentX, currentY, window)
            if (i < stepCount) {
                await sleep(stepDelayMs)
            }
        }
        this.injectPointer(x2, y2, 0, window)
    }

    setTestMode(enabled: boolean): void {
        this.app.setTestMode(enabled);
    }

    exitApp(code: int): void {
        const win = this.app.firstWindow();
        // @SuppressWarnings("implicit-truthiness")
        if (win && win.redrawer) {
            win.redrawer.closeFrame();
        }
        this.app.requestExit();
    }

    requestExit(): void {
        this.app.requestExit();
    }

    async copyToClipboard(text: string): Promise<void> {
        systemClipboard().setText(text);
    }

    async getClipboardText(): Promise<string> {
        return await systemClipboard().getText();
    }

    async copyImageToClipboard(data: Data): Promise<void> {
        systemClipboard().setImageData(data);
    }
}

function resolveUrl(provider: UrlProvider | undefined, app: ApplicationContext): string | undefined {
    if (provider === undefined) return undefined
    if (typeof provider === 'function') {
        return provider(app)
    }
    return provider
}

export class AppImpl implements ApplicationContext, GraspCommandHandler, STFCommandHandler, DispatcherOwner {
    @memo
    private content: (app: ApplicationContext, userData?: jsonx.JsonElement) => void
    private options?: ApplicationOptions
    readonly userData?: jsonx.JsonElement
    private control: ApplicationControl
    readonly appName: string
    _shallExit: boolean = false
    private windows = new Array<WindowNode>()
    private graspAdaptor?: GraspAdaptor
    private stfAdaptor?: STFAdaptor
    // Test mode fields
    private testMode: boolean = false

    // Application font scale (accessibility text-size multiplier), default 1.0.
    readonly fontScale: MutableState<number>

    private dispatcher?: Dispatcher
    private httpClient?: HttpClient

    // Persistent storage for application settings and data
    persistentStorage?: PersistentStorage
    // Resource manager for centralized resource loading
    private resourceManager?: ResourceManager
    // Haptic feedback center — created lazily on first access
    private _hapticCenter?: HapticCenter | undefined
    private _hapticCenterResolved: boolean = false

    static start(@memo ui: (app: ApplicationContext, userData?: jsonx.JsonElement) => void, options?: ApplicationOptions, userData?: string): AppImpl {
        const app = new AppImpl(ui, options, parseHostUserData(userData))
        app.assignContent()
        return app
    }

    enter(): boolean {
        if (this.eventLoopIteration(getTimestamp())) {
            this.renderLoopIterationSync()
        }
        return !this.shallExit()
    }

    stop(): void {
        this.dispose()
    }

    onError(error: Error): void {
        console.log(`DISPATCHER ERROR: ${error}. ${error.stack}`)
    }

    shallExit(): boolean {
        return this._shallExit
    }
    requestExit(): void {
        this._shallExit = true
        this.graspAdaptor?.close()
        this.stfAdaptor?.close()
        this.frameWaiter.wakeup()

        if (Platform.os == OS.Android) {
            const win = this.firstWindow()
            // @SuppressWarnings("implicit-truthiness")
            if (win && win.redrawer) {
                win.redrawer.exitApp(0)
            }
        }
    }

    setTestMode(enabled: boolean): void {
        this.testMode = enabled
    }

    showUIInspector(show: boolean): void {
        uiInspectorShow(show)
    }

    showUIStats(show: boolean): void {
        if (show)
            RuntimeProfiler.enable()
        else
            RuntimeProfiler.disable()
    }

    /**
     * Wake the event loop for one iteration (non-blocking).
     * Used by getFrameDataThen() to unblock the event loop in test mode.
     */
    wakeupForFrame(): void {
        this.frameWaiter.wakeup()
    }

    constructor(
        @memo
        content: (app: ApplicationContext, userData?: jsonx.JsonElement) => void,
        options?: ApplicationOptions,
        userData?: jsonx.JsonElement
    ) {
        this.content = content
        this.options = options
        this.userData = userData
        this.control = new ControlInterfaceImpl(this)
        this.appName = resolveAppName(options)

        initCurrentStateManager(true)

        const scale = options?.fontScale ?? 1.0
        this.fontScale = mutableState<number>(scale > 0 ? scale : 1.0)
        this.renderError = mutableState<string | undefined>(undefined)

        this.initIo()

        this.perfObserver = new FrameTimingObserver()
        if (options?.perf === true) {
            RuntimeProfiler.enable()
        }

        // Set DataLoader asset root for resolving asset:// URLs
        // Read ARKUI3_ASSETS_DIR env var (set by CLI runner), fallback to "." (CWD)
        const assetsDir = Process.current().getEnv("ARKUI3_ASSETS_DIR")
        if (assetsDir.length > 0) {
            DataLoader.setAssetRoot(assetsDir)
        } else {
            DataLoader.setAssetRoot(".")
        }

        // Resolve graspUrl — may be a lambda receiving ApplicationContext
        // so the app can read persisted settings before connection.
        const graspUrl = resolveUrl(options?.graspUrl, this)
        if (graspUrl !== undefined) {
            this.graspAdaptor = new GraspAdaptor(this, graspUrl, AppImpl.getSharedHttpClient())

            // Set DataLoader base URL for resolving relative HTTP paths from connection config
            const graspConfig = parseGraspProxyString(graspUrl)
            if (graspConfig !== undefined) {
                DataLoader.setBaseUrl(`http://${graspConfig.host}:${graspConfig.port}`)
            }

            this.graspAdaptor?.connect().catch((e: Error) => {
                console.log("[APP] grasp connection failed: " + e.message)
            })
        }

        // Initialize STF if URL provided
        const stfUrl = resolveUrl(options?.stfUrl, this)
        if (stfUrl !== undefined) {
            this.stfAdaptor = new STFAdaptor(this, stfUrl, AppImpl.getSharedHttpClient())
            this.stfAdaptor?.connect().catch((e: Error) => {
                console.log("[APP] STF connection failed: " + e.message)
            })
        }
        try {
            // the callback function is called right after the application is initialized
            options?.onInitApp?.(this, this.control)
        } catch (error) {
            console.log('[APP] onInitApp: ' + errorAsString(error))
        }
    }

    static getSharedHttpClient(): HttpClient {
        return AppImpl.httpClient!
    }

    static httpClient?: HttpClient

    // TODO: rework!
    initAppWindow(windowNode: WindowNode): void {
        const headless = this.options?.headless ?? false
        const newWindowRedrawer = new CoreRedrawer(headless)
        windowNode.windowDrawer = new WindowDrawer(this, windowNode, newWindowRedrawer)
        newWindowRedrawer.setDrawer(windowNode.windowDrawer)
        let flags = 0
        if (this.options?.headless === true) {
            flags |= FrameFlag_Headless
        }
        if (this.options?.undecorated === true) {
            flags |= FrameFlag_NoDecorations
        }
        if (this.options?.transparent === true) {
            flags |= FrameFlag_Transparent
        }
        if (this.options?.resizable === false) {
            flags |= FrameFlag_NoResize
        }
        // @SuppressWarnings("implicit-truthiness")
        if (this.options?.appId) {
            newWindowRedrawer.setAppId(this.options?.appId!)
        }
        newWindowRedrawer.makeWindow(
            windowNode.options.title ?? this.options?.appTitle ?? "ArkUI3",
            this.options?.frameWidth ?? 800,
            this.options?.frameHeight ?? 600,
            flags
        )
        const iconData = this.options?.iconData
        const iconW = this.options?.iconWidth
        const iconH = this.options?.iconHeight
        // @SuppressWarnings("implicit-truthiness")
        if (iconData && iconW && iconH) {
            newWindowRedrawer.setWindowIcon(
                iconData.address(),
                iconW,
                iconH
            )
        }
        this.addWindow(windowNode)
    }

    firstWindow(): WindowNode | undefined {
        return this.windows[0]
    }

    getWindow(index: int): WindowNode | undefined {
        if (index >= 0 && index < this.windows.length) {
            return this.windows[index]
        }
        return undefined
    }

    getWindowCount(): int {
        return this.windows.length
    }

    getWindowById(id: string): WindowNode | undefined {
        for (let i: int = 0; i < this.windows.length; i++) {
            if (this.windows[i].options.id === id) {
                return this.windows[i]
            }
        }
        return undefined
    }

    addWindow(window: WindowNode): void {
        const id = window.options.id
        if (id !== undefined && id.length > 0) {
            if (this.getWindowById(id) !== undefined) {
                throw new Error(`Window with id '${id}' already exists`)
            }
        }
        this.windows.push(window)
    }

    removeWindow(window: WindowNode): void {
        let index = this.windows.findIndex((wnd) => wnd == window)
        if (index >= 0) {
            this.windows.splice(index, 1)
        }
        if (this.windows.length == 0) this.requestExit()
    }

    requestRedraw(): void {
        for (const drawer of this.windows) {
            drawer.redrawer.needRedraw()
        }
    }

    setApplicationFontScale(scale: number): void {
        this.fontScale.value = scale > 0 ? scale : 1.0
    }

    private isSync = true
    private frameWaiter = PipeWaiter.create()!

    appLoop(): void {
        this.assignContent()
        while (!this.shallExit()) {
            // In test mode, block until harness requests a frame via getFrameDataThen()
            if (this.testMode) {
                this.frameWaiter.wait(-1)
                if (this.shallExit()) break
            }
            if (this.isSync) {
                // Wake dispatchers only on cross-iteration work — a capture request
                // (needDraw) or an inspector/profiler overlay — not on damage an
                // animation creates and drains within one iteration (which carries
                // no dispatcher backpressure). Sampling before the iteration is
                // what excludes that animation damage, and it's what stops an idle
                // or animated loop from storming every dispatcher at frame rate.
                const hadRenderWork = this.hasRenderWork()
                if (!this.appLoopIterationSync()) break
                if (hadRenderWork) {
                    this.uiWaiter?.wakeupAll()
                }
            } else {
                if (this.eventLoopIteration(getTimestamp())) {
                    this.renderLoopIteration()
                }
            }
        }
        this.dispose()
        console.log(`event loop done`)
        console.log("[EXIT] appLoop: returning from EventLoop")
    }

    getScreenSemanticsInternal(includeInvisible: boolean = false): string | undefined {
        const firstWin = this.firstWindow()
        if (firstWin === undefined) return undefined
        const rootNode = this.getRootNode()
        if (rootNode === undefined) return undefined
        const node = rootNode.value
        // @SuppressWarnings("constant-condition")
        if (node === undefined) return undefined
        const semanticDrawer = firstWin.getSemanticDrawer()
        return ComponentHierarchyDumper.dumpHierarchyWithSemantics(node, semanticDrawer, includeInvisible)
    }

    getRootComponentNodeInternal(windowId?: string): ComponentNode | undefined {
        if (windowId !== undefined) {
            // WindowNode is itself the subtree root for that window's content.
            return this.getWindowById(windowId)
        }
        const rootNode = this.getRootNode()
        if (rootNode === undefined) return undefined
        return rootNode.value
    }

    getPerfSnapshotInternal(): PerfSnapshot | undefined {
        return this.perfObserver?.snapshot()
    }

    enablePerfProfilerInternal(enabled: boolean): void {
        if (enabled) {
            RuntimeProfiler.enable()
        } else {
            RuntimeProfiler.disable()
        }
    }

    static disposeApp(): void {
        const instance = getNamedValue<AppImpl>(InternalNamedStates.APPLICATION)
        instance.dispose()
    }

    private dispose(): void {
        try {
            // the callback function is called just before the application is disposed
            this.options?.onDeinitApp?.(this)
        } catch (error) {
            console.log('[APP] onDeinitApp: ' + errorAsString(error))
        }
        // Close all window frames on the main thread — never from a Dispatcher callback.
        // closeFrame frees native rendering data, and drawSync may still be using it
        // if closeFrame is called from the worker thread.
        for (let i = 0; i < this.windows.length; i++) {
            this.windows[i].redrawer.closeFrame()
        }
        this.persistentStorage?.dispose()
        this.appNode?.dispose()
        callScheduledCallbacks()

        if (this.httpClient) {
            this.httpClient?.shutdown()
            this.httpClient = undefined
        }
        if (this.dispatcher) {
            console.log("[EXIT] AppImpl.dispose: BEFORE dispatcher.shutdown()")
            this.dispatcher?.shutdown()
            console.log("[EXIT] AppImpl.dispose: AFTER dispatcher.shutdown()")
            this.dispatcher = undefined
        }

        this.graspAdaptor?.close()
        this.stfAdaptor?.close()
        this.resourceManager?.dispose()
        this.uiWaiter?.cleanup()
    }

    private initIo() {
        const waiter = new UIWaiter(this.options?.headless)
        this.uiWaiter = waiter
        const pipeWaiter = PipeWaiter.create()!
        this.dispatcher = new Dispatcher(pipeWaiter, this, waiter)
        this.httpClient = new HttpClient(waiter)
        if (!AppImpl.httpClient) {
            AppImpl.httpClient = this.httpClient
        }
    }

    appLoopIterationSync(): boolean {
        if (this.shallExit()) {
            this.dispose()
            return false
        }
        const headlessIdle = this.options?.headless == true && !this.testMode
        if (headlessIdle) {
            // Register the idle pipe before rendering so a dispatcher wakeup that
            // lands mid-render (a streamed chunk) writes the pipe, persisting until
            // the idle block below reads it — otherwise the wakeup is lost and the
            // chunk waits out the full idle poll.
            this.uiWaiter?.registerSleeping(this.frameWaiter)
        }
        let renderedThisIteration = false
        let drawElapsedMs: long = 0
        if (this.eventLoopIteration(getTimestamp())) {
            const drawStartMs = getTimestamp()
            renderedThisIteration = this.renderLoopIterationSync()
            drawElapsedMs = getTimestamp() - drawStartMs
        }
        if (!this.testMode) {
            this.waitIdleIfNeeded(renderedThisIteration, drawElapsedMs)
        }
        if (headlessIdle) {
            this.uiWaiter?.unregisterSleeping(this.frameWaiter)
        }
        return true
    }

    assignContent(): void {
        const manager = getCurrentStateManager()
        manager.namedState(InternalNamedStates.APPLICATION, () => this)
        manager.namedState(InternalNamedStates.FONT_SCALE, () => this.fontScale)
        // assign state manager for the dispatcher's thread
        this.getDispatcher().setTimeout(() => { setCurrentStateManager(manager) }, 0)
        this.timer = createAnimationTimer(getTimestamp())
        // Promote OHOS theme as the system default (hoisted out of the memo
        // lambda — this is a one-time module-level mutation, not reactive state).
        setSystemTheme(OhosThemeLight)
        this.appNode = memoRoot<ComponentNode>(new RootNode(), () => {
            UseComponentInfo({ name: "Root" })
            withSystemTheme() {
                Window({
                    title: this.options?.appTitle,
                    transparent: this.options?.transparent,
                    mode: this.options?.windowMode,
                    monitor: this.options?.monitor,
                    onKeyDown: this.options?.onKeyDown,
                }) {
                    this.content(this, this.userData)
                }
            }
        })
        try {
            this.recomputeInnerState()
        } catch (e) {
            console.error(`Error computing UI: ${e} ${e.stack}`)
            this.renderError.value = `Error computing UI: ${e}`
        }
    }

    recomputeInnerState(): void {
        // Here we evaluate the actual app state.
        this.appNode?.value
    }

    // @SuppressWarnings("late-initialization")
    appNode!: ComputableState<ComponentNode>
    /** Last UI compute error, surfaced as a red crash screen instead of a black one. */
    renderError: MutableState<string | undefined>
    timer?: MutableState<long> = undefined
    private uiWaiter?: UIWaiter
    private frameCount = 0
    private perfObserver?: FrameTimingObserver

    eventLoopIteration(timestamp: long): boolean {
        try {
            this.frameCount++
            const maxIter = this.options?.maxIterations
            if (maxIter !== undefined && maxIter > 0 && this.frameCount > maxIter) {
                this._shallExit = true
                return false
            }
            this.persistentStorage?.serialize()
            this.timer!.value = timestamp
            callScheduledCallbacks()
            Coroutine.Schedule()
            if (!this.testMode) {
                if (this.options?.headless == true) {
                    // Headless has no vsync, so the loop is not paced here; it is
                    // damage-gated in waitIdleIfNeeded() after render. Drain
                    // callbacks scheduled by coroutines resumed above: a streamed
                    // text chunk delivered on a resumed read loop enqueues its state
                    // update here and must be applied this iteration, otherwise the
                    // idle gate would block with fresh work still queued.
                    callScheduledCallbacks()
                } else {
                    // Windowed: non-blocking event poll (timeoutUs = 0). No sleep here —
                    // the loop is paced by vsync (swapInterval = 1): swapBuffers blocks
                    // until the next vblank, giving a stable, tear-free frame rate locked
                    // to the display's refresh signal.
                    this.uiWaiter!.wait(0)
                }
            }
            return true
        } catch (e) {
            console.log("[APP] eventLoop throws " + e)
            console.log('[APP] ', e.stack)
            return true
        }
    }

    private pendingDraws = new AtomicInt(0)

    private waitDrawComplete() {
        let maxWait = 100
        for (let i = 0; i < maxWait; i++) {
            if (this.pendingDraws.load() == 0) break
            usleep(1000)
        }
    }

    renderLoopIteration(): void {
        try {
            // frame timing is always-on telemetry, but the clock reads are
            // direct interop calls — skip them entirely when recording is off
            const observer = this.perfObserver
            // @SuppressWarnings("redundant-non-null-assertion")
            const trackFrameTiming = observer !== undefined && observer!.isEnabled()
            const frameStartUs: long = trackFrameTiming ? Libc.gettimeofday_us() : 0
            updateStateManager()
            const afterUpdateUs: long = trackFrameTiming ? Libc.gettimeofday_us() : 0
            this.recomputeInnerState()
            const afterRecomputeUs: long = trackFrameTiming ? Libc.gettimeofday_us() : 0
            this.waitDrawComplete()
            for (let win of this.windows) {
                this.pendingDraws.fetchAdd(1)
                win.redrawer.draw().then(() => {
                    this.pendingDraws.fetchSub(1)
                })
            }
            if (trackFrameTiming) {
                const afterDrawUs = Libc.gettimeofday_us()
                observer?.recordFrame(
                    frameStartUs,
                    afterUpdateUs - frameStartUs,
                    afterRecomputeUs - afterUpdateUs,
                    afterDrawUs - afterRecomputeUs,
                )
            }
        } catch (e) {
            console.log("[APP] eventLoop throws " + e)
            console.log('[APP] ', e.stack)
        }
    }

    private renderLoopIterationSync(): boolean {
        try {
            const observer = this.perfObserver
            // @SuppressWarnings("redundant-non-null-assertion")
            const trackFrameTiming = observer !== undefined && observer!.isEnabled()
            const frameStartUs: long = trackFrameTiming ? Libc.gettimeofday_us() : 0
            updateStateManager()
            const afterUpdateUs: long = trackFrameTiming ? Libc.gettimeofday_us() : 0
            this.recomputeInnerState()
            const afterRecomputeUs: long = trackFrameTiming ? Libc.gettimeofday_us() : 0
            // Damage is recorded by recomputeInnerState and drained by drawSync;
            // capture it here — the only window where damage-driven work
            // (animations, state updates) is visible to the idle gate. Without it
            // a live animation reads as "idle" and is throttled to the idle poll.
            const rendered = this.hasRenderWork()
            for (let win of this.windows) {
                win.redrawer.drawSync()
            }
            if (trackFrameTiming) {
                const afterDrawUs = Libc.gettimeofday_us()
                observer?.recordFrame(
                    frameStartUs,
                    afterUpdateUs - frameStartUs,
                    afterRecomputeUs - afterUpdateUs,
                    afterDrawUs - afterRecomputeUs,
                )
            }
            return rendered
        } catch (e) {
            console.log("[APP] eventLoop throws " + e)
            console.log('[APP] ', e.stack)
            return false
        }
    }

    /**
     * True when any window has pending render work: queued damage regions, a
     * redraw request (which also covers pending frame captures), or a live
     * inspector/profiler overlay. Mirrors WindowDrawer.onDraw's gate.
     */
    private hasRenderWork(): boolean {
        for (let i = 0; i < this.windows.length; i++) {
            if (this.windows[i].windowDrawer.needsRender()) {
                return true
            }
        }
        return false
    }

    /**
     * Idle gate for the sync loop. When there is render work, headless paces at
     * 60 Hz (no vsync); windowed returns immediately and lets the next
     * draw's swapBuffers block at vsync. When there is nothing to render, block
     * instead of free-running: headless blocks on the wakeable pipe (woken by
     * streaming I/O, timers, grasp commands via UIWaiter.wakeupAll, and by
     * wakeupForFrame), windowed blocks on GLFW events (glfwWaitEventsTimeout —
     * input wakes it immediately, the poll bounds streaming latency).
     */
    private waitIdleIfNeeded(renderedThisIteration: boolean, drawElapsedMs: long): void {
        if (this.shallExit()) {
            return
        }
        // renderedThisIteration covers damage-driven work (animations, state
        // updates) that drawSync drained; hasRenderWork() covers cross-iteration
        // signals (capture needDraw, inspector/profiler) that survive the draw.
        if (this.hasRenderWork() || renderedThisIteration) {
            if (this.options?.headless == true) {
                this.frameWaiter.wait(HEADLESS_FRAME_INTERVAL_MS)
            } else {
                this.throttleWindowedFrameRate(drawElapsedMs)
            }
            return
        }
        if (this.options?.headless == true) {
            this.frameWaiter.wait(HEADLESS_IDLE_POLL_MS)
        } else {
            this.uiWaiter!.wait(WINDOWED_IDLE_POLL_US)
        }
    }

    // On Wayland eglSwapBuffers is asynchronous — the compositor's vsync signal
    // is the wl_surface.frame callback delivered through the event loop, so
    // swapBuffers does NOT block. Block here (glfwWaitEventsTimeout) so the loop
    // waits for that callback instead of free-running; the timeout is only a
    // fallback when the frame callback is late. When the callback (or vsync via
    // X11) already paced the draw, this is a near-zero sleep.
    private throttleWindowedFrameRate(drawElapsedMs: long): void {
        const budgetMs = HEADLESS_FRAME_INTERVAL_MS.toLong()
        if (drawElapsedMs < budgetMs) {
            this.uiWaiter!.wait(
                ((budgetMs - drawElapsedMs) * 1000).toInt()
            )
        }
    }

    // Inject a click event at the given coordinates
    injectClick(x: int, y: int): boolean {
        const firstWindow = this.firstWindow()
        if (firstWindow !== undefined) {
            const win = firstWindow
            const drawer = win.windowDrawer
            // @SuppressWarnings("unreachable-statement", "implicit-truthiness")
            if (!drawer) return false
            drawer.injectClick(x, y)
            return true
        }
        return false
    }

    // Get root component node
    getRootNode(): ComputableState<ComponentNode> | undefined {
        return this.appNode
    }

    // Get ApplicationControl for grasp commands
    getApplicationControl(): ApplicationControl {
        return this.control
    }

    // Get the shared HttpClient singleton for application-wide HTTP/WebSocket operations
    getHttpClient(): HttpClient {
        return this.httpClient!
    }

    // Get the shared Dispatcher singleton for application-wide timer scheduling
    getDispatcher(): Dispatcher {
        return this.dispatcher!
    }

    private graspMessageListeners: GraspMessageListener[] = []

    addGraspMessageListener(listener: GraspMessageListener): void {
        this.graspMessageListeners.push(listener)
    }

    removeGraspMessageListener(listener: GraspMessageListener): void {
        const idx = this.graspMessageListeners.indexOf(listener)
        if (idx >= 0) {
            this.graspMessageListeners.splice(idx, 1)
        }
    }

    // Handle arbitrary JSON data sent via the grasp send_json protocol.
    // Tries the onGraspMessage option first, then registered listeners.
    // First non-undefined response wins; falls back to default success.
    onGraspMessage(data: jsonx.JsonElement): jsonx.JsonElement | undefined {
        const handler = this.options?.onGraspMessage
        if (handler !== undefined) {
            const response = handler(this, data)
            if (response !== undefined) return response
        }
        for (let i = 0; i < this.graspMessageListeners.length; i++) {
            const response = this.graspMessageListeners[i](data)
            if (response !== undefined) return response
        }
        return undefined
    }

    /**
     * Returns the application's persistent storage, creating it lazily on first access.
     *
     * The storage path is derived from the canonical application name.
     * The actual storage backend is selected by {@link PersistentStorage.createStorage}.
     *
     * @returns the persistent storage instance for this application
     */
    getPersistentStorage(): PersistentStorage {
        let storage = this.persistentStorage
        if (!storage) {
            storage = new PersistentStorage(this.appName)
            this.persistentStorage = storage
        }
        return storage
    }

    /**
     * Returns the application's HapticCenter, creating it lazily on first access.
     *
     * The HapticCenter wraps a platform Haptics instance and provides scene-based
     * haptic feedback with policy, throttling, and capability checks.
     *
     * Set ApplicationOptions.hapticCenter to undefined to disable haptics entirely.
     *
     * @returns the HapticCenter, or undefined if haptics are unavailable or disabled
     */
    getHapticCenter(): HapticCenter | undefined {
        if (this._hapticCenterResolved) return this._hapticCenter
        this._hapticCenterResolved = true

        // Use the pre-configured instance from options, or create a default
        const opts = this.options
        if (opts !== undefined && opts.hapticCenter !== undefined) {
            this._hapticCenter = opts.hapticCenter
            return this._hapticCenter
        }

        // Create default HapticCenter from platform Haptics.
        const haptics = Haptics.create()
        if (haptics.isSupported()) {
            this._hapticCenter = new HapticCenter(haptics)
        }
        return this._hapticCenter
    }

    // Get resource manager for centralized resource loading
    getResourceManager(): ResourceManager {
        if (!this.resourceManager) {
            this.resourceManager = new ResourceManager()
        }
        return this.resourceManager!
    }

    async copyToClipboard(text: string): Promise<void> {
        await this.control.copyToClipboard(text)
    }

    async getClipboardText(): Promise<string> {
        return await this.control.getClipboardText()
    }

    async copyImageToClipboard(data: Data): Promise<void> {
        await this.control.copyImageToClipboard(data)
    }

    getServiceUrl(): string | undefined {
        return resolveUrl(this.options?.stfUrl, this) ?? resolveUrl(this.options?.graspUrl, this)
    }

    // Cleanup resources (called on error or exit)
    cleanupResources(): void {

    }

}

/*
Host-supplied user data.

The host embedder passes an arbitrary JSON-serializable object alongside the
entry class (e.g. `ArktsXComponent({ appEntryClass, userData })` on OHOS).
It travels the launch chain as its serialized JSON text and is parsed here,
so the app entry function receives it as an optional second argument.

Returns undefined when the host passed nothing; unparseable text is logged
and treated the same way.
*/
function parseHostUserData(json?: string): jsonx.JsonElement | undefined {
    if (json === undefined || json.length === 0) return undefined
    try {
        return JSON.parseJsonElement(json)
    } catch (error) {
        console.error(`[APP] invalid host userData JSON: ${error}`)
        return undefined
    }
}

/*
Launches the application with the given entry component and options.

This is the main entry point for desktop applications. Call it from
`main()` after initializing crash handlers. Returns a promise resolving
to an [ApplicationControl] handle.

```ets
function main() {
  Libc.initCrashHandlers()
  RunApplication(MyApp, {
    appTitle: "My App",
    frameWidth: 800,
    frameHeight: 600
  })
}
```

For headless mode (testing, grasp), set [ApplicationOptions.graspUrl] or
[ApplicationOptions.headless] in options. For mobile, subclass
[AppEntryLauncher] instead.

See also: [ApplicationOptions], [ApplicationEntry], [AppEntryLauncher]
*/
export function RunApplication(
    @memo
    ui: (app: ApplicationContext, userData?: jsonx.JsonElement) => void,
    options?: ApplicationOptions,
    userData?: string
): void {
    const app = new AppImpl(@memo()(context: ApplicationContext, data?: jsonx.JsonElement) => {
        try {
            ui(context, data)
        } catch (error) {
            const message = context.appName + ' crashed: ' + errorAsString(error)
            ScrollableColumn({
                color: Color.Blue,
                sizePolicy: SizePolicy.Stretched,
            }) {
                Text(message, { fontSize: 12, oneline: false, color: Color.White })
            }
            console.log(message)
        }
    }, options, parseHostUserData(userData))
    configureSystemFlags(app, options)
    try {
        app.appLoop()
    } catch (e) {
        console.error("[APP] entry failed: " + e)
        // @SuppressWarnings("implicit-truthiness")
        if (e.stack) {
            console.error('[APP] ' + e.stack)
        }
    } finally {
        app.stop()
    }
}

export function RunApplication(
    @memo
    ui: (app: ApplicationContext) => void,
    options?: ApplicationOptions,
    userData?: string
): void {
    RunApplication(applicationEntry(ui), options, userData)
}

export class ComponentFlagData {
    currentComponent: ComponentNode | undefined // Currently highlighted component
    active: boolean = false // Indicates whether the component is currently active (true) or inactive (false)
    topComponent: ComponentNode | undefined // Initial component under mouse

    reset(): void {
        this.currentComponent = undefined
        this.active = false
        this.topComponent = undefined
    }
}

export class Ref<T> {
    private _value: T
    protected constructor(value: T) {
        this._value = value
    }
    static create<T>(value: T): Ref<T> { return new Ref<T>(value) }
    set(value: T): void {
        this._value =value
    }
    get(): T {
        return this._value
    }
}

export function getOrCreateData<T>(key: string, flag: ActionFlag, creator: () => T): T {
    // @SuppressWarnings("unchecked-cast")
    const map = flag.data as Map<string, Object>
    let comp = map.get(key)
    // @SuppressWarnings("implicit-truthiness")
    if (!comp) {
        map.set(key, comp = creator() as Object)
    }
    // @SuppressWarnings("unchecked-cast")
    return comp as T
}

function configureSystemFlags(app: AppImpl, options?: ApplicationOptions) {
    // Skip if already configured (allows multiple RunApplication calls)
    if (ActionFlags.get("Koala System Flags") !== undefined) return

    // enable/disable system flags
    ActionFlags.add("Koala System Flags", { on: options?.enableDebug ?? false, internal: true })

    ActionFlags.add("Show Stats", {}, (flag: ActionFlag) => app.showUIStats(flag.on))
        .withShortcut(Key.F, {
            primary: true,
            modifiers: keyboardModifiers(KeyboardModifiers.Control, KeyboardModifiers.Shift),
            action: (flag: ActionFlag) => {
                flag.switchFlag();
                (app).requestRedraw()
            },
            description: "Switch show stats"
        } as KeyboardShortcutOptions)

    ActionFlags.addWithData("Show UI Inspector", new Map<string, Object>(), {}, (flag: ActionFlag) => app.showUIInspector(flag.on))
        .withShortcut(Key.U, {
            primary: true,
            modifiers: keyboardModifiers(KeyboardModifiers.Control, KeyboardModifiers.Shift),
            action: (flag: ActionFlag) => {
                flag.switchFlag()
                const flagData = getOrCreateData<ComponentFlagData>("component", flag, () => new ComponentFlagData())
                flagData.reset()

                const drawSelectedLayersComponents = getOrCreateData<Ref<boolean>>("drawSelectedLayersComponents", flag, () => Ref.create(false))
                drawSelectedLayersComponents.set(!drawSelectedLayersComponents.get());
                (app).requestRedraw()
            },
            description: "Switch UI inspector"
        } as KeyboardShortcutOptions)
        .withShortcut(Key.Y, {
            primary: true,
            modifiers: keyboardModifiers(KeyboardModifiers.Control, KeyboardModifiers.Shift),
            action: (flag: ActionFlag) => {
                const mouseViewCoordinate = getOrCreateData<Ref<boolean>>("trackMouse", flag, () => Ref.create(false))
                mouseViewCoordinate.set(!mouseViewCoordinate.get());
                (app).requestRedraw()
            },
            description: "Track mouse"
        } as KeyboardShortcutOptions)
        .withShortcut(Key.H, {
            primary: true,
            modifiers: keyboardModifiers(KeyboardModifiers.Control, KeyboardModifiers.Shift),
            action: (flag: ActionFlag) => {
                const drawLayerChildren = getOrCreateData<Ref<boolean>>("drawLayerChildren", flag, () => Ref.create(false))
                drawLayerChildren.set(!drawLayerChildren.get());
                (app).requestRedraw()
            },
            description: "Highlight layer hierarchy"
        } as KeyboardShortcutOptions)
        .withShortcut(Key.Q, {
            primary: true,
            modifiers: keyboardModifiers(KeyboardModifiers.Control, KeyboardModifiers.Shift),
            action: (flag: ActionFlag) => {
                const drawChildrenRef = getOrCreateData<Ref<boolean>>("drawChildren", flag, () => Ref.create(false))
                drawChildrenRef.set(!drawChildrenRef.get());
                (app).requestRedraw()
            },
            description: "Highlight children"
        } as KeyboardShortcutOptions)
        .withShortcut(Key.Up, {
            primary: false,
            modifiers: keyboardModifiers(KeyboardModifiers.Control, KeyboardModifiers.Shift),
            action: (flag: ActionFlag) => {
                const comp = getOrCreateData<ComponentFlagData>("component", flag, () => new ComponentFlagData())
                const node = comp.currentComponent

                // @SuppressWarnings("redundant-non-null-assertion", "implicit-truthiness")
                if (flag.on && node && node!.parent) {
                    // @SuppressWarnings("redundant-non-null-assertion")
                    comp.currentComponent = node!.parent as ComponentNode
                    comp.active = true;
                    (app).requestRedraw()
                }
            },
            description: "Navigate to parent"
        } as KeyboardShortcutOptions)
        .withShortcut(Key.Down, {
            primary: false,
            modifiers: keyboardModifiers(KeyboardModifiers.Control, KeyboardModifiers.Shift),
            action: (flag: ActionFlag) => {
                const comp = getOrCreateData<ComponentFlagData>("component", flag, () => new ComponentFlagData())
                const node = comp.currentComponent

                // @SuppressWarnings("redundant-non-null-assertion", "implicit-truthiness")
                if (flag.on && node && node!.components.length > 0) {
                    // @SuppressWarnings("redundant-non-null-assertion")
                    comp.currentComponent = node!.components[0]
                    comp.active = true;
                    (app).requestRedraw()
                }
            },
            description: "Navigate to child"
        } as KeyboardShortcutOptions)
        .withShortcut(Key.Left, {
            primary: false,
            modifiers: keyboardModifiers(KeyboardModifiers.Control, KeyboardModifiers.Shift),
            action: (flag: ActionFlag) => {
                const comp = getOrCreateData<ComponentFlagData>("component", flag, () => new ComponentFlagData())
                const drawLayerChildren = getOrCreateData("drawLayerChildren", flag, () => Ref.create(false)).get()

                // @SuppressWarnings("implicit-truthiness")
                if (!drawLayerChildren && flag.on && comp.currentComponent) {
                    const currentNode = comp.currentComponent!
                    const parent = currentNode.parentComponent
                    if (parent) {
                        const siblings = parent.components
                        const currentIndex = siblings.indexOf(currentNode)
                        if (currentIndex > 0) {
                            comp.currentComponent = siblings[currentIndex - 1]
                            comp.active = true
                        }
                    }
                } else {
                    const targetLayerIndex = getOrCreateData<Ref<int>>("targetLayerIndex", flag, () => Ref.create(0))
                    targetLayerIndex.set(targetLayerIndex.get() - 1)
                }
                (app).requestRedraw()
            },
            description: "Navigate to left sibling"
        } as KeyboardShortcutOptions)
        .withShortcut(Key.Right, {
            primary: false,
            modifiers: keyboardModifiers(KeyboardModifiers.Control, KeyboardModifiers.Shift),
            action: (flag: ActionFlag) => {
                const comp = getOrCreateData<ComponentFlagData>("component", flag, () => new ComponentFlagData())
                const drawLayerChildren = getOrCreateData("drawLayerChildren", flag, () => Ref.create(false)).get()

                // @SuppressWarnings("implicit-truthiness")
                if (!drawLayerChildren && flag.on && comp.currentComponent) {
                    const currentNode = comp.currentComponent!
                    const parent = currentNode.parentComponent
                    if (parent) {
                        const siblings = parent.components
                        const currentIndex = siblings.indexOf(currentNode)
                        if (currentIndex < siblings.length - 1) {
                            comp.currentComponent = siblings[currentIndex + 1]
                            comp.active = true
                        }
                    }
                } else {
                    const targetLayerIndex = getOrCreateData<Ref<int>>("targetLayerIndex", flag, () => Ref.create(0))
                    targetLayerIndex.set(targetLayerIndex.get() + 1)
                }
                (app).requestRedraw()
            },
            description: "Navigate to right sibling"
        } as KeyboardShortcutOptions)
}

class RootNode extends ComponentNode {
    constructor() {
        super(ComponentType.RootNode)
        this._drawer = EmptyDrawer
    }
}

/*
The type of a memoized application entry function.

Passed to [RunApplication] or returned by [UserView.getApp]. The function
receives an [ApplicationContext] and builds the UI tree.

```ets
@memo
function MyApp(context: ApplicationContext) {
  // Build UI here
}

RunApplication(MyApp)
```

See also: [RunApplication], [UserView], [ApplicationContext]
*/
export type ApplicationEntry = @memo (context: ApplicationContext, userData?: jsonx.JsonElement) => void

export function applicationEntry(@memo ui: (context: ApplicationContext) => void): ApplicationEntry {
    return @memo()(context: ApplicationContext) => ui(context)
}

/*
Abstract class for platform-specific (mobile) application views.

Subclass to create a mobile entry point. Implement [getApp] to return
the application's entry function and [getOptions] to configure the window.

```ets
class MainUserView extends UserView {
  private width: long
  private height: long

  constructor(width: long, height: long) {
    super()
    this.width = width
    this.height = height
  }

  getApp(): ApplicationEntry { return applicationEntry(MyApp) }
  getOptions(): ApplicationOptions {
    return { appTitle: "My App", frameWidth: this.width.toInt(), frameHeight: this.height.toInt() }
  }
}
```

See also: [AppEntryLauncher], [ApplicationEntry], [ApplicationOptions]
*/
export abstract class UserView {
    abstract getApp(): ApplicationEntry
    abstract getOptions(): ApplicationOptions
}

export class AppEntry {
    static start(view: UserView, userData?: string): Object {
        return AppImpl.start(view.getApp(), view.getOptions(), userData)
    }

    static enter(handle: Object): boolean {
        return (handle as AppImpl).enter()
    }

    static stop(handle: Object): void {
        (handle as AppImpl).stop()
    }

}

/*
AppEntry for native (mobile) launchers.

Subclass and call [start] with an actual [UserView] to launch on mobile
platforms. For desktop apps, use [RunApplication] instead.

```ets
export class MainLauncher extends AppEntryLauncher {
  static start(width: long, height: long, userData: string): void {
    AppEntryLauncher.start(new MainUserView(width, height), userData)
  }
}
```

See also: [UserView], [RunApplication]
*/
export class AppEntryLauncher {
    private static appHandle?: Object = undefined

    /**
     * Platform context init — called by native StartApplication() before
     * start(). Receives the platform handles (JavaVM*, Activity on Android)
     * and forwards them to the utils ForeignContext store.
     *
     * Signature "ll:" (two longs) — called via ANI from PandaVMLoader.cc.
     */
    static setForeignContext(env: pointer, ctx: pointer): void {
        provideForeignContext(env, ctx)
    }

    static start(view: UserView, userData?: string): void {
        try {
            AppEntryLauncher.appHandle = AppEntry.start(view, userData)
        } catch (e) {
            console.error(e.stack)
        }
    }

    static enter(): boolean {
        try {
            return AppEntry.enter(AppEntryLauncher.appHandle!)
        } catch (e) {
            console.error(e.stack)
            return false
        }
    }

    static stop(): void {
        try {
            AppEntry.stop(AppEntryLauncher.appHandle!)
        } catch (e) {
            console.error(e.stack)
        }
    }
}

/**
 * Resolve the canonical application name for storage paths and platform-specific directories.
 *
 * Resolution logic:
 * 1. On Android, prefers {@link ApplicationOptions.bundleName}
 *    (required for scoped storage under {@code Android/data/<bundleName>}).
 *    Falls through to appTitle if bundleName is empty.
 * 2. On all other platforms, uses trimmed {@link ApplicationOptions.appTitle}.
 * 3. If the resolved name is still empty, falls back to {@code 'ArkUI3 App'}.
 *
 * @param options - optional application options
 * @returns the canonical application name
 */
function resolveAppName(options?: ApplicationOptions): string {
    if (Platform.os == OS.Android) {
        const name = options?.bundleName?.trim() ?? ''
        if (name.length > 0) { return name }
    }
    const title = options?.appTitle?.trim() ?? ''
    return title.length > 0 ? title : 'ArkUI3 App'
}

/**
 * Formats an error as a string including its stack trace (if available).
 * Replaces tab characters in the stack trace with 4 spaces
 * for consistent indentation in log output.
 *
 * @param error - the error to format for log output
 * @returns the formatted error string with optional stack trace
 */
function errorAsString(error: Error): string {
    const stack = error.stack
    // @SuppressWarnings("implicit-truthiness")
    return stack
        ? error.toString() + '\n' + stack.replaceAll('\t', '    ')
        : error.toString()
}
