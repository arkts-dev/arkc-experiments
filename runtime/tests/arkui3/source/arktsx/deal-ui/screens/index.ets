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

// Headless screenshot + semantics capture for one .dealui program. Each run
// renders the file once in one brightness and writes a frame PNG plus the
// semantic tree JSON (the same payload the grasp channel relays as get_screen /
// screenshot), so a batch of runs over several programs yields the data a light/
// dark M3-conformance report is written from.
//
//   DEAL_UI_SOURCE=examples/m3/settings.dealui \
//   DEAL_UI_DARK=0 DEAL_UI_CASE=settings-light DEAL_UI_OUT=screens/golden \
//   GENERATE_GOLDEN=1 npm run run:screens

import { memo } from 'arkui.incremental.runtime.annotations'
import { MutableState, remember, rememberMutableState } from "arkui.incremental.runtime"
import {
    ApplicationContext,
    HeadlessTestMode,
    HeadlessTestOptions,
    HeadlessTestStep,
    PaletteModel,
    runHeadlessTest,
} from "arktsx.ui"
import { Process, readFileSync } from "arktsx.io"
import { Libc } from "arktsx.libc"
import {
    ActionDispatcher,
    DealUiRuntime,
    DealUiSurface,
    Value,
    ViewLogic,
    ViewProgram,
    applyViewAction,
    buildBuiltinRegistry,
    initialStateFrom,
    parseDealUi,
    provideDealUiRuntime,
    topicAccentOf,
    wrapRootWithTheme,
} from "../lib/index"

/** The phone form-factor frame the demo renders its preview at. */
const FRAME_WIDTH: int = 440
const FRAME_HEIGHT: int = 950
/** The one font the framework's own headless tests register for machine-independence. */
const FONT_FILE: string = "../framework/resources/fonts/HarmonyOS_Sans.ttf"

// Set once before runHeadlessTest; read once by the memo app. A fresh process
// renders one program in one brightness, so these never need to be reactive.
let gProgram: ViewProgram = new ViewProgram()
let gLogic: ViewLogic = new ViewLogic()
let gRoot: string = ""
let gDark: boolean = false

function lastViewName(program: ViewProgram): string {
    if (program.views.length === 0) {
        return ""
    }
    return program.views[program.views.length - 1].name
}

/** The memo app rendered headlessly: the deal-ui surface, nothing else. */
@memo
function DealUiScreenApp(context: ApplicationContext): void {
    const initial = gLogic.initial.length > 0 ? initialStateFrom(gLogic) : Value.ofObject()
    const state = rememberMutableState<Value>(initial)
    const dispatch: ActionDispatcher = (name: string, fields: Value): void => {
        state.value = applyViewAction(gLogic, state.value, name, fields)
    }
    const paletteModel = rememberMutableState<PaletteModel>(PaletteModel.M3Expressive)
    const runtime = remember(() => new DealUiRuntime(state, dispatch, buildBuiltinRegistry(), paletteModel))
    provideDealUiRuntime(runtime) {
        DealUiSurface(gProgram, gRoot, gDark)
    }
}

/** The program's topic name: the `DEAL_UI_TOPIC` override, or the file's basename. */
function topicOf(sourcePath: string): string {
    const topic = Process.current().getEnv("DEAL_UI_TOPIC")
    if (topic.length > 0) {
        return topic
    }
    const slash = sourcePath.lastIndexOf("/")
    const dot = sourcePath.lastIndexOf(".")
    if (dot <= slash) {
        return sourcePath.substring(slash + 1)
    }
    return sourcePath.substring(slash + 1, dot)
}

function renderCase(sourcePath: string, dark: boolean, caseName: string, outDir: string): void {
    let source = ""
    try {
        source = readFileSync(sourcePath)
    } catch (e) {
        console.error("[screens] cannot read " + sourcePath + ": " + e.message)
        Libc.exit(2)
        return
    }
    // The improvement procedure seeds the theme from the program's topic; the
    // harness bakes that seed into the source as a `ui.Theme(accent:)` wrapper so
    // the render is exactly what an improved program would draw. The surface
    // detects the wrapper and themes the page chrome from it; a source without
    // one renders the plain default theme.
    const accent = topicAccentOf(topicOf(sourcePath))
    source = wrapRootWithTheme(source, accent)
    const program = parseDealUi(source)
    if (program.views.length === 0) {
        console.error("[screens] no views in " + sourcePath)
        Libc.exit(1)
        return
    }
    gProgram = program
    gLogic = program.logic
    gRoot = lastViewName(program)
    gDark = dark

    const steps: HeadlessTestStep[] = [
        { name: "screen", captureFrame: true, captureSemantics: true },
    ]
    const options: HeadlessTestOptions = {
        testName: caseName,
        frameWidth: FRAME_WIDTH,
        frameHeight: FRAME_HEIGHT,
        goldenDir: outDir,
        mode: HeadlessTestMode.Generation,
        captureSemantics: true,
        fontFiles: [FONT_FILE],
    }
    runHeadlessTest(DealUiScreenApp, steps, options)
}

export function main(): void {
    Libc.initCrashHandlers()
    const sourcePath = Process.current().getEnv("DEAL_UI_SOURCE")
    if (sourcePath.length === 0) {
        console.error("[screens] DEAL_UI_SOURCE is required (path to a .dealui file)")
        Libc.exit(2)
        return
    }
    const dark = Process.current().getEnv("DEAL_UI_DARK") === "1"
    const caseEnv = Process.current().getEnv("DEAL_UI_CASE")
    const outEnv = Process.current().getEnv("DEAL_UI_OUT")
    renderCase(
        sourcePath,
        dark,
        caseEnv.length > 0 ? caseEnv : "screen",
        outEnv.length > 0 ? outEnv : "screens/golden",
    )
    Libc.exit(0)
}
