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

// Desktop entry for the scene demo. The demo UI itself lives in the lib
// target (lib/demo.ets) so platform launchers (lib/main.ets on OHOS) can
// reach it; this wrapper only drives the desktop window.

import { ApplicationContext, ApplicationControl, ApplicationOptions, RunApplication, WindowMode, getGraspProxyEnv } from "arktsx.ui"
import { Key, KeyboardEvent } from "arktsx.graphics"
import { Libc } from "arktsx.libc"
import { SceneDemoApp } from "arktsx.scene"

const GRASP_DEFAULT = "arkts-scene@localhost:4001"

// 'f' toggles fullscreen. Captures the app control handle on init and tracks
// the current mode so the shortcut flips between fullscreen and floating.
class FullscreenToggle {
    control: ApplicationControl | undefined = undefined
    isFullscreen: boolean = false
    lastToggleTime: long = 0
}

function sceneDemoOptions(width: int, height: int): ApplicationOptions {
    // Drivable by the grasp tooling out of the box (screenshots, clicks,
    // tree dumps); GRASP_PROXY overrides the device name/endpoint.
    const toggle = new FullscreenToggle()
    return {
        appTitle: "Scene Demo",
        frameWidth: width,
        frameHeight: height,
        enableDebug: true,
        graspUrl: getGraspProxyEnv() ?? GRASP_DEFAULT,
        onInitApp: (_app: ApplicationContext, control: ApplicationControl): void => {
            toggle.control = control
        },
        onKeyDown: (event: KeyboardEvent): void => {
            if (event.key === Key.Escape) {
                toggle.control?.requestExit()
                return
            }
            if (event.key === Key.F) {
                // The GLFW bridge folds key-repeat into "down", so a held key
                // (or a slow release) delivers several Down events per press;
                // debounce to honor exactly one toggle per press.
                if (event.timestamp - toggle.lastToggleTime < 150) return
                toggle.lastToggleTime = event.timestamp
                toggle.isFullscreen = !toggle.isFullscreen
                toggle.control?.requestWindowMode(
                    toggle.isFullscreen ? WindowMode.Fullscreen : WindowMode.Floating
                )
            }
        },
        // Leave the process when the app is torn down (window closed), like
        // the other demos — otherwise the native scene engine keeps it alive.
        onDeinitApp: (): void => {
            Libc.exit(0)
        },
    }
}

export function main(): void {
    Libc.initCrashHandlers()
    RunApplication(SceneDemoApp, sceneDemoOptions(1280, 800))
}
