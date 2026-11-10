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

import webview from '@ohos.web.webview'

// Module-level host -> native bridge. Set by ArktsXComponent once its
// NativeModuleContext is available; WebviewHostBridge uses it to push page
// state back into the koala app's WebViewState.
let nativePushState:
    ((url: string, title: string, progress: number, loading: boolean, canGoBack: boolean, canGoForward: boolean) => void)
    | undefined = undefined

export function setWebviewStatePusher(
    fn: (url: string, title: string, progress: number, loading: boolean, canGoBack: boolean, canGoForward: boolean) => void
): void {
    nativePushState = fn
}

/**
 * OpenHarmony host `Web`-component shim for the `@arktsx/webview` module.
 *
 * ArkWeb's `Web` component cannot be instantiated natively and cannot share a
 * surface with the XComponent that hosts the ArkTS VM, so the browser is this
 * host-side ArkUI `Web` component placed as a SIBLING of the XComponent in the
 * same page `Stack` (see `ArktsXComponent.build()`), layered above it with
 * `zIndex` + `HitTestMode.Block`.
 *
 * Command flow (koala app -> browser surface):
 *
 *   arktsx.webview.WebViewController.loadUrl(...)
 *     -> WebViewNative.loadUrl(handle, url)        [ANI, inside the Panda VM]
 *     -> webview-ohos.cc loadUrl()                 [thin native stub]
 *     -> NativeModuleContext NAPI channel           [native -> host, Phase-3 seam]
 *     -> WebviewHostBridge.postCommand("loadUrl", url)
 *     -> WebviewHost.drainAndDispatch() -> controller.loadUrl(url)
 *
 * State flow (browser surface -> koala app):
 *
 *   Web.onPageBegin/onProgressChange/onPageEnd/onTitleReceive
 *     -> WebviewHostBridge.pushPageEvent(...)
 *     -> NativeModuleContext NAPI channel           [host -> native, Phase-3 seam]
 *     -> WebViewState polled getters -> WebViewController.poll()
 *
 * The native `webview-ohos.cc` backend is a documented no-op stub today, so the
 * two "NativeModuleContext NAPI channel" hops above are the marked integration
 * seam; everything on the host side is already live and drivable.
 */

/** A single command relayed from the native module to the host `Web` component. */
export interface WebviewCommand {
    command: string
    args: string[]
}

/**
 * Process-wide bridge between the native webview module and the host `Web`
 * component. A plain singleton (not component state) so native code can reach it
 * through NAPI without holding an ArkUI component reference.
 */
export class WebviewHostBridge {
    private static controller: webview.WebviewController | undefined = undefined
    private static pending: WebviewCommand[] = []
    // Mirrors the native WebViewState so the koala controller.poll() getters can
    // be fed back through the host -> native channel.
    static url: string = ''
    static title: string = ''
    static progress: number = 0
    static loading: boolean = false
    static canGoBack: boolean = false
    static canGoForward: boolean = false

    static attachController(controller: webview.WebviewController): void {
        WebviewHostBridge.controller = controller
    }

    static detachController(): void {
        WebviewHostBridge.controller = undefined
    }

    /** Enqueues a command from the native side. */
    static postCommand(command: string, ...args: string[]): void {
        WebviewHostBridge.pending.push({ command: command, args: args })
    }

    /** Drains queued commands; the host component executes them on its controller. */
    static drainCommands(): WebviewCommand[] {
        const out = WebviewHostBridge.pending
        WebviewHostBridge.pending = []
        return out
    }

    /** Records a page event from a `Web` callback (host -> native direction). */
    static pushUrl(url: string): void {
        WebviewHostBridge.url = url
    }

    static pushTitle(title: string): void {
        WebviewHostBridge.title = title
    }

    static pushProgress(progress: number): void {
        WebviewHostBridge.progress = progress
    }

    static pushLoading(loading: boolean): void {
        WebviewHostBridge.loading = loading
    }

    static pushCanGoBack(canGoBack: boolean): void {
        WebviewHostBridge.canGoBack = canGoBack
    }

    static pushCanGoForward(canGoForward: boolean): void {
        WebviewHostBridge.canGoForward = canGoForward
    }

    /** Forward the mirrored state into the koala app's native WebViewState. */
    static syncToNative(): void {
        if (nativePushState) {
            nativePushState(WebviewHostBridge.url, WebviewHostBridge.title, WebviewHostBridge.progress,
                WebviewHostBridge.loading, WebviewHostBridge.canGoBack, WebviewHostBridge.canGoForward)
        }
    }
}

/**
 * Host `Web` component. Renders nothing until a "show" command arrives (issued
 * by the native `create()` once the bridge is wired), then hosts an ArkWeb `Web`
 * bound to a single `WebviewController` that executes relayed commands.
 */
@Component
export struct WebviewHost {
    @Prop initialUrl: string = ''
    @Prop javascriptEnabled: boolean = true
    @State private webVisible: boolean = false
    @State private active: boolean = true
    @State private pageUrl: string = ''
    @State private webX: number = 0
    @State private webY: number = 0
    @State private webW: number = 0
    @State private webH: number = 0
    private controller: webview.WebviewController = new webview.WebviewController()
    private pollTimer: number = -1

    aboutToAppear(): void {
        WebviewHostBridge.attachController(this.controller)
        // Host side (DevEco runtime, not the koala Panda VM), so setInterval is
        // allowed here; it wakes the component to drain the command queue.
        this.pollTimer = setInterval(() => {
            this.drainAndDispatch()
        }, 16)
    }

    aboutToDisappear(): void {
        if (this.pollTimer >= 0) {
            clearInterval(this.pollTimer)
            this.pollTimer = -1
        }
        WebviewHostBridge.detachController()
    }

    private drainAndDispatch(): void {
        const commands = WebviewHostBridge.drainCommands()
        for (const cmd of commands) {
            this.execute(cmd)
        }
    }

    private execute(cmd: WebviewCommand): void {
        switch (cmd.command) {
            case 'show': {
                this.webVisible = true
                this.active = true
                break
            }
            case 'hide': {
                // Deactivate (invisible + input-transparent) but keep the Web
                // node mounted — removing it tears down the ArkWeb renderer and
                // backgrounds/freezes the ability on tab switch.
                this.active = false
                break
            }
            case 'loadUrl': {
                // Drive the URL via the reactive `src` binding rather than
                // WebviewController.loadUrl: the controller is not attached
                // until the Web node renders, so a direct loadUrl here throws.
                if (cmd.args.length > 0) this.pageUrl = cmd.args[0]
                break
            }
            case 'setBounds': {
                // "x,y,w,h" from the koala app's OnBoundsChange; positions the
                // sibling overlay over the webview's reserved layout box.
                const parts = cmd.args.length > 0 ? cmd.args[0].split(',') : []
                if (parts.length === 4) {
                    this.webX = parseInt(parts[0])
                    this.webY = parseInt(parts[1])
                    this.webW = parseInt(parts[2])
                    this.webH = parseInt(parts[3])
                }
                break
            }
            case 'loadHtml': {
                const html = cmd.args.length > 0 ? cmd.args[0] : ''
                const baseUrl = cmd.args.length > 1 ? cmd.args[1] : undefined
                this.controller.loadData(html, 'text/html', 'utf-8', baseUrl)
                break
            }
            case 'goBack': {
                if (this.controller.accessBackward()) this.controller.backward()
                break
            }
            case 'goForward': {
                if (this.controller.accessForward()) this.controller.forward()
                break
            }
            case 'reload': {
                this.controller.refresh()
                break
            }
            case 'stopLoading': {
                this.controller.stop()
                break
            }
            case 'evaluateJavaScript': {
                if (cmd.args.length > 0) this.controller.runJavaScript(cmd.args[0])
                break
            }
            default:
                break
        }
    }

    build(): void {
        if (this.webVisible) {
            Web({
                src: this.pageUrl.length > 0 ? this.pageUrl : (this.initialUrl.length > 0 ? this.initialUrl : 'about:blank'),
                controller: this.controller,
                renderMode: RenderMode.SYNC_RENDER
            })
                .width(this.active ? (this.webW > 0 ? this.webW : '100%') : 0)
                .height(this.active ? (this.webH > 0 ? this.webH : '100%') : 0)
                .margin({ top: this.webY, left: this.webX })
                .clip(true)
                .visibility(this.active ? Visibility.Visible : Visibility.Hidden)
                .enabled(this.active)
                .javaScriptAccess(this.javascriptEnabled)
                .onControllerAttached(() => {
                    this.drainAndDispatch()
                })
                .onPageBegin((event) => {
                    WebviewHostBridge.pushUrl(event.url)
                    WebviewHostBridge.pushLoading(true)
                    WebviewHostBridge.syncToNative()
                })
                .onProgressChange((event) => {
                    WebviewHostBridge.pushProgress(event.newProgress)
                    WebviewHostBridge.syncToNative()
                })
                .onPageEnd((event) => {
                    WebviewHostBridge.pushUrl(event.url)
                    WebviewHostBridge.pushProgress(100)
                    WebviewHostBridge.pushLoading(false)
                    WebviewHostBridge.syncToNative()
                })
                .onTitleReceive((event) => {
                    WebviewHostBridge.pushTitle(event.title)
                    WebviewHostBridge.syncToNative()
                })
                .hitTestBehavior(HitTestMode.None)
        }
    }
}
