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

import { memo } from 'arkui.incremental.runtime.annotations'
import { FontStyle } from 'arktsx.graphics'
import {
    Alignment,
    ApplicationContext,
    Button,
    Color,
    Column,
    Container,
    Row,
    RunApplication,
    ScrollableColumn,
    Stepper,
    rememberStepperState,
    StepperState,
    Text,
    withTheme,
    AmbientTheme,
    SizePolicy,
    indents
} from "arktsx.ui"
import {
    MutableState,
    rememberMutableState,
    RepeatByArray,
    toCallsiteID
} from "arkui.incremental.runtime"
import {
    A2UIThemeLight,
    SurfaceRoot,
    Surface,
    SurfaceManager,
    SurfaceServerActionCallback,
    ServerAction,
    currentSurfaceManager
} from "arktsx.a2ui"
import {
    Libc
} from "arktsx.libc"
import {
    Process,
    readFileSync
} from "arktsx.io"
import {
    runAllCases
} from "./engine"
import {
    OutputMode,
    LLMProvider,
    Suite,
    ALL_OUTPUT_MODES,
    outputModeLabel,
    modeDef,
    allProviderKeys,
    providerLabel,
    SUITE_OPTIONS,
    suiteLabel,
} from "./types"
import { runHeadless } from "./headless"

const PREVIEW_MS: int = 5000

async function delay(app: ApplicationContext, ms: int): Promise<void> {
    await app.getDispatcher().setTimeoutAsync(async (): Promise<void> => { }, ms)
}

function isHeadless(): boolean {
    return Process.current().getEnv("HEADLESS") == "1" ? true : false
}

// Human-readable comma-separated list of selected mode labels.
function selectedModesText(selected: OutputMode[]): string {
    if (selected.length == 0) { return "none" }
    let s: string = ""
    for (let i: int = 0; i < selected.length; i++) {
        if (i > 0) { s = s + ", " }
        s = s + outputModeLabel(selected[i])
    }
    return s
}

// ─── ChoicePicker ────────────────────────────────────────────────────────────
// Generic toggle-button picker. Buttons auto-size to their label text.
// Pass configuration (single/multi, "All" label) via ChoicePickerOpts.

interface ChoicePickerOpts {
    multipleChoice: boolean
    allLabel: string
}

@memo
function ChoicePicker<T>(
    selected: MutableState<T[]>,
    options: T[],
    labelFor: (item: T) => string,
    opts: ChoicePickerOpts
) {
    const selBg: Color = AmbientTheme().colors.base.primary
    const offBg: Color = Color.gray(190)
    Row({ heightPolicy: SizePolicy.Wrapped }) {
        // "All" toggle — only in multi-choice mode.
        if (opts.multipleChoice) {
            Button({
                backgroundColor: selected.value.length == options.length ? selBg : offBg,
                onClick: () => {
                    if (selected.value.length == options.length) {
                        selected.value = []
                    } else {
                        const next: T[] = []
                        for (let i: int = 0; i < options.length; i++) {
                            next.push(options[i])
                        }
                        selected.value = next
                    }
                }
            }) {
                Text(opts.allLabel, { color: selected.value.length == options.length ? Color.White : Color.Black })
            }
        }
        // Per-option buttons — no fixed width, auto-size to label text.
        RepeatByArray(options,
            (item: T, index: int) => index,
            (item: T) => {
                Button({
                    backgroundColor: selected.value.indexOf(item) >= 0 ? selBg : offBg,
                    onClick: () => {
                        if (!opts.multipleChoice) {
                            selected.value = Array.of<T>(item)
                            return
                        }
                        const cur: T[] = selected.value
                        const idx: int = cur.indexOf(item)
                        if (idx >= 0) {
                            const next: T[] = []
                            for (let i: int = 0; i < cur.length; i++) {
                                if (cur[i] != item) { next.push(cur[i]) }
                            }
                            selected.value = next
                        } else {
                            const next: T[] = []
                            for (let i: int = 0; i < options.length; i++) {
                                const opt: T = options[i]
                                if (opt == item || cur.indexOf(opt) >= 0) { next.push(opt) }
                            }
                            selected.value = next
                        }
                    }
                }) {
                    Text(labelFor(item), { color: selected.value.indexOf(item) >= 0 ? Color.White : Color.Black })
                }
            }
        )
    }
}

@memo
function BenchmarkSettings(
    provider: MutableState<LLMProvider[]>,
    selectedModes: MutableState<OutputMode[]>,
    suite: MutableState<Suite[]>,
    roundsState: StepperState
) {
    // Provider — single-select.
    Text("LLM Provider", { fontStyle: FontStyle.BOLD })
    ChoicePicker(provider, allProviderKeys(), providerLabel, { multipleChoice: false, allLabel: "" })

    // Output modes — multi-select.
    Text("OutputMode", { fontStyle: FontStyle.BOLD })
    ChoicePicker(selectedModes, ALL_OUTPUT_MODES, outputModeLabel, { multipleChoice: true, allLabel: "All" })

    // Suite — single-select.
    Text("Suite", { fontStyle: FontStyle.BOLD })
    ChoicePicker(suite, SUITE_OPTIONS, suiteLabel, { multipleChoice: false, allLabel: "" })

    // Rounds stepper.
    Text("Rounds", { fontStyle: FontStyle.BOLD })
    Stepper({ state: roundsState, minValue: 1, maxValue: 10, step: 1 })

    const provLabel: string = provider.value.length > 0 ? providerLabel(provider.value[0]) : "none"
    const suiteName: string = suite.value.length > 0 ? suiteLabel(suite.value[0]) : "none"
    Text("provider: " + provLabel + "  ·  suite: " + suiteName + "  ·  modes: " + selectedModesText(selectedModes.value) + "  ·  rounds: " + roundsState.value.toString(), { color: Color.Black })
}

@memo
function LLMResponseWidget(
    mode: OutputMode,
    lastCase: string,
    lastResp: string,
    showRender: boolean
) {
    if (showRender && modeDef(mode).needsStreaming) {
        const manager: SurfaceManager = currentSurfaceManager()

        // Scrollable column of ALL rendered cards (each case = its own card-N surface, built live).
        Text("rendered cards (live, scroll): " + lastCase, { color: Color.Black })
        ScrollableColumn({ color: Color.gray(220), padding: indents(6), sizePolicy: SizePolicy.Stretched }) {
            RepeatByArray(manager.surfaceIds.value,
                (id: string, index: int) => toCallsiteID(id),
                (id: string, index: int) => {
                    Container({ color: Color.gray(240), padding: indents(8) }) {
                        Column({ contentGap: 4 }) {
                            Text(id, { color: Color.gray(128) })
                            Surface(id)
                        }
                    }
                }
            )
        }
    } else {
        // Raw model output, with expand/collapse.
        const expanded: MutableState<boolean> = rememberMutableState<boolean>(false)
        Button({
            width: 140,
            backgroundColor: AmbientTheme().colors.state.hover,
            onClick: () => { expanded.value = !expanded.value }
        }) {
            Text(expanded.value ? "▼ collapse" : "▶ expand", { color: Color.White })
        }
        Text("last response (" + lastCase + "):", { color: Color.Black })
        if (expanded.value) {
            Text(lastResp, { color: Color.Black })
        } else {
            Text(lastResp.length > 800 ? lastResp.substring(0, 800) + "…" : lastResp, { color: Color.Black })
        }
    }
}

@memo
function BenchmarkApp(context: ApplicationContext) {
    const provider: MutableState<LLMProvider[]> = rememberMutableState<LLMProvider[]>([LLMProvider.DEEPSEEK])
    const selectedModes: MutableState<OutputMode[]> = rememberMutableState<OutputMode[]>([OutputMode.DIRECT_JSON])
    const suite: MutableState<Suite[]> = rememberMutableState<Suite[]>([Suite.DESKTOP])
    const roundsState: StepperState = rememberStepperState(3)

    withTheme(A2UIThemeLight) {
        const onServerAction: SurfaceServerActionCallback =
            (surface: string, event: ServerAction, manager: SurfaceManager) => { }
        SurfaceRoot(onServerAction) {
            Column({
                contentAlignment: Alignment.StartTop,
                alignment: Alignment.StartTop,
                contentGap: 10,
                backgroundColor: AmbientTheme().colors.background.surface
            }) {
                Text("GenUI Benchmark (arkui3)", { fontStyle: FontStyle.BOLD })

                BenchmarkSettings(
                    provider,
                    selectedModes,
                    suite,
                    roundsState
                )

                const status: MutableState<string> = rememberMutableState<string>("ready")
                const runs: MutableState<int> = rememberMutableState<int>(0)
                Text(`status: ${status.value}  runs: ${runs.value}`, { color: Color.Black })

                const lastCase: MutableState<string> = rememberMutableState<string>("")
                const lastResp: MutableState<string> = rememberMutableState<string>("")
                const sm = currentSurfaceManager()

                // Unified "Run" — runs all selected modes sequentially.
                Button({
                    width: 90,
                    backgroundColor: AmbientTheme().colors.base.primary,
                    onClick: () => {
                        const modes: OutputMode[] = selectedModes.value
                        if (modes.length == 0 || provider.value.length == 0 || suite.value.length == 0) {
                            status.value = "no modes/provider/suite selected"
                            return
                        }
                        const prov: LLMProvider = provider.value[0]
                        const su: Suite = suite.value[0]
                        const r: int = roundsState.value
                        runs.value = runs.value + 1
                        status.value = "Run: " + providerLabel(prov) + " " + suiteLabel(su) + " " + modes.length.toString() + " modes " + r.toString() + " rounds..."
                        const runOne = (mode: OutputMode): Promise<string> => {
                            return runAllCases(
                                prov, mode, su, sm,
                                (caseId: string) => { lastCase.value = caseId },
                                (msg: string) => { status.value = msg },
                                async () => { await delay(context, PREVIEW_MS) },
                                (caseId: string, resp: string) => {
                                    lastCase.value = caseId
                                    lastResp.value = resp
                                },
                                r
                            )
                        }
                        let chain: Promise<string> = runOne(modes[0])
                        for (let m: int = 1; m < modes.length; m++) {
                            chain = chain.then((prev: string): Promise<string> => {
                                status.value = prev
                                return runOne(modes[m])
                            })
                        }
                        chain.then((s: string) => { status.value = s })
                            .catch((e: Error) => {
                                status.value = "error: " + e.message
                                console.log("[bench] RUN FAILED provider=" + prov + " error=" + e.message)
                            })
                    }
                }) {
                    Text("Run", { color: Color.White })
                }

                // View toggle: rendered A2UI cards (direct_json only) vs raw model text.
                const showRender: MutableState<boolean> = rememberMutableState<boolean>(true)
                Button({
                    width: 160,
                    backgroundColor: AmbientTheme().colors.state.hover,
                    onClick: () => {
                        showRender.value = !showRender.value
                    }
                }) {
                    Text(showRender.value ? "view: render" : "view: text", { color: Color.White })
                }

                // Pass first selected mode for the render/text view toggle.
                const currentMode: OutputMode = selectedModes.value.length > 0 ? selectedModes.value[0] : OutputMode.DIRECT_JSON
                LLMResponseWidget(
                    currentMode,
                    lastCase.value,
                    lastResp.value,
                    showRender.value
                )
            }
        }
    }
}

export function main(): void {
    Libc.initCrashHandlers()
    if (isHeadless()) {
        runHeadless()
    } else {
        RunApplication(BenchmarkApp, {
            appTitle: "GenUI Benchmark",
            frameWidth: 560,
            frameHeight: 800,
            enableDebug: true,
            headless: false
        })
    }
}
