/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

import { memo } from "arkui.incremental.runtime.annotations"
import { Libc } from "arktsx.libc"
import { Process, readFileBinarySync, readFileSync } from "arktsx.io"
import { ApplicationContext, ApplicationControl, PersistentStorage, RunApplication } from "arktsx.ui"
import {
    AestheticProfileId,
    AestheticsCascade,
    CascadeConfig,
    CascadeInput,
    MeasuredBox,
    dumpToBoxes,
    jpegBase64OfFrame,
    judgementToJSON,
    parseAestheticProfile,
    pixelFrameFromPng,
    visionJudgeConfigFromEnv,
    visionJudgeConfigFromValues
} from "arktsx.aesthetics"
import { browserSettingsStorage, settingsApiKeyState, settingsEndpointState, settingsModelState } from "./settings"

/**
 * Standalone aesthetics judge for external callers (grasp flows, scripts):
 * give it a screenshot and/or a grasp hierarchy-dump JSON, get the cascade
 * judgement as one machine JSON line on stdout:
 *
 *   UI_JUDGE_PNG=shot.png npm run -C arktsx/a2ui-browser ui-judge
 *   UI_JUDGE_DUMP=tree.json UI_JUDGE_PNG=shot.png npm run -C arktsx/a2ui-browser ui-judge
 *
 * Judge wiring (key/model/endpoint): AESTHETICS_VISION_* / LITELLM_API_KEY /
 * GLM_API_KEY / OPENROUTER_API_KEY / API_KEY from the environment first, then
 * the a2ui-browser settings page's persisted values — whoever configured the
 * GUI has a working CLI. Profile: UI_JUDGE_PROFILE (default us); intent for the
 * fit axis: UI_JUDGE_INTENT. Prints "[UI-JUDGE] <json>"; exits 2 on bad usage,
 * 1 on failure, 0 on success. L1/L2/L3 need the PNG, L0 needs the dump; with
 * both, one judgement attributes across all layers.
 */

function envValue(name: string): string {
    return Process.current().getEnv(name)
}

/** Judge wiring: environment first, then the browser's persisted settings. */
function judgeConfig(storage: PersistentStorage | undefined) {
    const fromEnv = visionJudgeConfigFromEnv()
    if (fromEnv !== undefined) {
        return fromEnv
    }
    if (storage === undefined) {
        return undefined
    }
    return visionJudgeConfigFromValues(
        settingsModelState(storage).value,
        settingsApiKeyState(storage).value,
        settingsEndpointState(storage).value)
}

function exitWith(control: ApplicationControl, code: int, message: string): void {
    console.log("[UI-JUDGE] " + message)
    control.exitApp(code)
    new StdProcess.ProcessManager().exit(code)
}

export function main(): void {
    Libc.initCrashHandlers()
    const pngPath = envValue("UI_JUDGE_PNG")
    const dumpPath = envValue("UI_JUDGE_DUMP")
    const intent = envValue("UI_JUDGE_INTENT")
    const screenId = pngPath.length > 0 ? pngPath : dumpPath

    RunApplication((ctx: ApplicationContext) => UiJudgeHost(ctx, pngPath, dumpPath, intent, screenId), {
        appTitle: "ui-judge",
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            app.getApplicationControl().setTestMode(true)
        },
    })
}

@memo
function UiJudgeHost(
    app: ApplicationContext,
    pngPath: string,
    dumpPath: string,
    intent: string,
    screenId: string
): void {
    const control = app.getApplicationControl()
    const dispatcher = app.getDispatcher()
    if (pngPath.length === 0 && dumpPath.length === 0) {
        dispatcher.setTimeout(() => {
            exitWith(control, 2, "usage: set UI_JUDGE_PNG (screenshot) and/or UI_JUDGE_DUMP (grasp hierarchy JSON)")
        }, 100)
        return
    }
    dispatcher.setTimeoutAsync(async (): Promise<void> => {
        try {
            const input = new CascadeInput(screenId)
            input.intent = intent

            if (dumpPath.length > 0) {
                const boxes = dumpToBoxes(readFileSync(dumpPath))
                if (boxes.length === 0) {
                    exitWith(control, 1, "error: dump has no measurable boxes: " + dumpPath)
                    return
                }
                input.boxes = boxes
                input.screenW = boxExtentX(boxes)
                input.screenH = boxExtentY(boxes)
                for (let i = 0; i < boxes.length; i++) {
                    if (boxes[i].id.length > 0 && input.componentIds.indexOf(boxes[i].id) < 0) {
                        input.componentIds.push(boxes[i].id)
                    }
                }
            }

            if (pngPath.length > 0) {
                const png = readFileBinarySync(pngPath)
                const frame = pixelFrameFromPng(png)
                png.close()
                if (frame === undefined) {
                    exitWith(control, 1, "error: not a decodable PNG: " + pngPath)
                    return
                }
                input.frame = frame
                input.jpegBase64 = jpegBase64OfFrame(frame)
                if (input.screenW <= 0.0) {
                    input.screenW = frame.width.toDouble()
                }
                if (input.screenH <= 0.0) {
                    input.screenH = frame.height.toDouble()
                }
            }

            const config = new CascadeConfig()
            const profileValue = envValue("UI_JUDGE_PROFILE")
            let profile = AestheticProfileId.US
            if (profileValue.length > 0) {
                profile = parseAestheticProfile(profileValue)
            }
            config.profile = profile
            // Gates annotate a screen; they must not short-circuit the cascade.
            // The judge always wants the L2 (and L3) verdict, so a screen that
            // trips an L0/L1 gate is still scored by the expensive layers.
            config.ignoreGates = true
            config.l2ParamPath = envValue("AESTHETICS_L2_PARAM")
            config.l2BinPath = envValue("AESTHETICS_L2_BIN")
            // The app context owns the HTTP client; the judge borrows it.
            // The browser's persisted settings are the key fallback so a GUI
            // configuration also powers this CLI.
            config.judge = judgeConfig(browserSettingsStorage())

            const cascade = new AestheticsCascade(app.getHttpClient(), config)
            const judgement = await cascade.assess(input)
            console.log("[UI-JUDGE] " + judgementToJSON(judgement))
            cascade.dispose()
            const frame = input.frame
            if (frame !== undefined) {
                frame.rgba.close()
            }
            control.exitApp(0)
            new StdProcess.ProcessManager().exit(0)
        } catch (failure) {
            exitWith(control, 1, "error: " + failure)
        }
    }, 100)
}

function boxExtentX(boxes: MeasuredBox[]): double {
    let max: double = 0
    for (let i = 0; i < boxes.length; i++) {
        if (boxes[i].visible && boxes[i].right() > max) {
            max = boxes[i].right()
        }
    }
    return max
}

function boxExtentY(boxes: MeasuredBox[]): double {
    let max: double = 0
    for (let i = 0; i < boxes.length; i++) {
        if (boxes[i].visible && boxes[i].bottom() > max) {
            max = boxes[i].bottom()
        }
    }
    return max
}
