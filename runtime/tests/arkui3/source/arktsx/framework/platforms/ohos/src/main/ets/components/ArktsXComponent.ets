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

import { AbilityLifecycleCallback, common, UIAbility } from '@kit.AbilityKit'
import { displaySync } from '@kit.ArkGraphics2D'
import display from '@ohos.display'
import NativeModuleContext from './NativeModuleContext'
import { extractRawfileAbcLibs, extractRawfileAssets } from './RawfileExtractor'
import { Log } from './Log'
import { Timer } from './Timer'
import { WebviewHost, WebviewHostBridge, setWebviewStatePusher } from './WebviewHost'

// Forwards ability foreground/background transitions to the koala app as
// Focus/Unfocus frame events. Only the two transitions we forward are
// overridden; the remaining AbilityLifecycleCallback methods keep their
// no-op defaults.
class FocusForwarder extends AbilityLifecycleCallback {
    private readonly focusGain: () => void
    private readonly focusLost: () => void

    constructor(focusGain: () => void, focusLost: () => void) {
        super()
        this.focusGain = focusGain
        this.focusLost = focusLost
    }

    onAbilityForeground(ability: UIAbility): void {
        this.focusGain()
    }

    onAbilityBackground(ability: UIAbility): void {
        this.focusLost()
    }
}

@Component
export struct ArktsXComponent {
    /**
     * FQN of the entry point to the managed part of the ArktsX framework. Pass it as follows:
     * ArktsXComponent({ appEntryClass: "com.example.AppEntryClass" })
     */
    appEntryClass: string = ''

    /**
     * Arbitrary user data for the app entry class: a JSON-serializable
     * object. It is forwarded up the guest launch chain and handed to the
     * app entry function as its optional second argument (parsed from JSON).
     */
    userData: Record<string, Object> | undefined = undefined

    private dispSync: displaySync.DisplaySync = displaySync.create()
    private context: common.UIAbilityContext | undefined = AppStorage.get<common.UIAbilityContext>('UIABILITY_CONTEXT')
    private nativeModule: NativeModuleContext | undefined = undefined
    private assetsReady: Promise<void> = Promise.resolve()
    private timer: Timer = new Timer()
    private lifecycleCallbackId: number = -1

    aboutToAppear(): void {
        this.timer = new Timer()
        Log.info('aboutToAppear (+0ms)')
        this.assetsReady = extractRawfileAssets(this.context!)
        // TODO: for testing variable refresh rate
        // this.dispSync.setExpectedFrameRateRange({ min: 30, max: 120, expected: 120})
        this.dispSync.on('frame', (frameInfo: displaySync.IntervalInfo) => {
            this.nativeModule?.vsync()
            this.nativeModule?.drainWebviewCommands()
        })
        this.dispSync.start()
        // Forward ability foreground/background to the koala app as Focus/
        // Unfocus frame events, so it can release hardware (camera, sensors)
        // when backgrounded. Must be delivered synchronously: the render loop
        // follows displaySync and stops while the window is invisible, so a
        // queued event would only drain after the next foreground.
        const appContext = this.context?.getApplicationContext()
        if (appContext) {
            this.lifecycleCallbackId = appContext.on('abilityLifecycle', new FocusForwarder(
                () => this.nativeModule?.setFocused(true),
                () => this.nativeModule?.setFocused(false)
            ))
        }
    }

    aboutToDisappear(): void {
        this.dispSync.off('frame')
        this.dispSync.stop()
        this.nativeModule?.stop()
        const appContext = this.context?.getApplicationContext()
        if (appContext && this.lifecycleCallbackId >= 0) {
            appContext.off('abilityLifecycle', this.lifecycleCallbackId, () => {})
        }
        Log.info('aboutToDisappear')
    }

    build(): void {
        Column(undefined) {
            Stack({ alignContent: Alignment.TopStart }) {
                XComponent({
                    id: "ARKUI3_XCOMPONENT_ID",
                    type: XComponentType.SURFACE,
                    libraryname: "arktsxcomponent"
                })
                .onLoad((ctx) => {
                    this.nativeModule = ctx as NativeModuleContext
                    const scale = display.getDefaultDisplaySync().densityPixels
                    // WINDOW_ID is set by EntryAbility on both SDK 20 and 26
                    let windowId: number = AppStorage.get<number>('WINDOW_ID') ?? -1
                    this.nativeModule.initialize(scale, this.getUIContext(), windowId)
                    this.nativeModule.registerWebviewBridge((command: string, arg1?: string, arg2?: string) => {
                        const args: string[] = []
                        if (arg1 !== undefined) args.push(arg1)
                        if (arg2 !== undefined) args.push(arg2)
                        WebviewHostBridge.postCommand(command, ...args)
                    })
                    setWebviewStatePusher((url: string, title: string, progress: number, loading: boolean, canGoBack: boolean, canGoForward: boolean) => {
                        this.nativeModule?.pushWebviewState(url, title, progress, loading, canGoBack, canGoForward)
                    })
                    // Register accessibility provider early — host is created later by the app.
                    const a11yOk = this.nativeModule.a11yInit("arkui3-main")
                    Log.info(`a11y provider registration: ${a11yOk ? "ok" : "failed"}`)
                    const libs = extractRawfileAbcLibs(this.context!)
                    this.assetsReady.then(() => {
                        // Pass the extracted assets dir (rawfile assets.zip → filesDir/assets)
                        // so the native glue can export ARKUI3_ASSETS_DIR before the VM loads —
                        // same contract as the Android runtime glue.
                        const userData = this.userData !== undefined ? JSON.stringify(this.userData) : undefined
                        this.nativeModule?.start(this.appEntryClass, libs[0], libs[1], `${this.context!.filesDir}/assets`, userData)
                        Log.debug(`build complete (+${this.timer.elapsed()}ms)`)
                    })
                })
                .width('100%')
                .height('100%')

                // ArkWeb host `Web` sibling overlay for @arktsx/webview. It sits
                // above the XComponent (zIndex) and, once shown by a "show"
                // command, blocks hit-testing (HitTestMode.Block on the inner Web
                // node) so the browser receives its own input. Renders nothing —
                // and so never intercepts input — until a webview is created.
                WebviewHost()
                    .zIndex(10)
                    .hitTestBehavior(HitTestMode.Transparent)
            }
            .width('100%')
            .height('100%')
        }
    }
}
