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

export default interface NativeModuleContext {
    initialize(scale: number, uiContext: Object, windowId: number): void
    start(appEntryClass: string, abcLibs: string, anLibs: string, assetsDir?: string, userData?: string): void
    vsync(): void
    stop(): void
    /** Register the OHOS accessibility provider. Returns true on success. */
    a11yInit(instanceId: string): boolean
    /** Send PAGE_CONTENT_UPDATE event to the OHOS a11y framework. */
    a11ySendTreeUpdatedEvent(): void
    /**
     * Forward an ability foreground/background transition to the koala app as
     * a Focus/Unfocus frame event. Delivered synchronously, so it still
     * arrives while the app is backgrounded and the render loop is stopped.
     */
    setFocused(focused: boolean): void
    /**
     * Register the webview command callback (native -> host bridge). The
     * `@arktsx/webview` native module calls `ohos_webview_send` (resolved via
     * dlsym) which forwards here; the host dispatches to WebviewHostBridge.
     */
    registerWebviewBridge(callback: (command: string, arg1?: string, arg2?: string) => void): void
    /** Drain queued webview commands (native -> host) and dispatch them to the registered callback. */
    drainWebviewCommands(): void
    /** Push page state back to the webview native module (host -> native). */
    pushWebviewState(url: string, title: string, progress: number, loading: boolean, canGoBack: boolean, canGoForward: boolean): void
}
