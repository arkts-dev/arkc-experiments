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

// Aesthetics measurement for the deal-ui player: capture the rendered screen
// (tree boxes + frame), run the layered cascade (L0 geometry, L1 pixels, L2
// local neural scorer, L3 remote vision judge), and show the report in a
// tabbed overlay (L0 / Local / Remote) with LLM config for the remote layer.
//
// The overlay follows the a2ui-browser aesthetics window L&F: score bars with
// green/amber/red color coding, a recessed tab strip, segmented option chips,
// labelled settings fields, and judge-finding badges — but with phone-sized
// type so the report is legible on the 440px form factor.

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    MutableState,
    RepeatByArray,
    rememberMutableState,
    toCallsiteID,
} from 'arkui.incremental.runtime'
import {
    Alignment,
    AnimatedVisibility,
    ApplicationContext,
    CheckBox,
    Color,
    Column,
    Container,
    HorizontalGlue,
    ImageByPathSVG,
    Layer,
    OrderType,
    Orientation,
    PaletteModel,
    ProgressBar,
    RoundedCorners,
    Row,
    Scrollable,
    SizePolicy,
    SvgIcons,
    Text,
    TextField,
    TextFieldState,
    TextStyle,
    indents,
    rememberScrollAdapter,
    rememberTextFieldState,
    roundedCorners,
    stroke,
    systemClipboard,
} from "arktsx.ui"
import { FontStyle, FrameData, PointerEvent } from "arktsx.graphics"
import { DEAL_UI_SURFACE_ID } from "../lib/index"
import {
    AestheticAxis,
    AestheticProfileId,
    AestheticSeverity,
    AestheticViolation,
    AestheticsCascade,
    CascadeConfig,
    CascadeInput,
    JudgeFinding,
    JudgementReport,
    VisionJudgeConfig,
    axisName,
    collectCaseScope,
    cropPixelFrame,
    getAestheticProfile,
    jpegBase64OfFrame,
    judgementToJSON,
    pixelFrameFromPng,
    visionJudgeConfigFromEnv,
    visionJudgeConfigFromValues,
} from "arktsx.aesthetics"

const PROFILE_IDS: AestheticProfileId[] = [
    AestheticProfileId.US, AestheticProfileId.EU, AestheticProfileId.CN, AestheticProfileId.JP
]

// The palette models the improvement mode can seed from, in the order the
// settings dropdown lists them. Tonal spot tints the secondary from the source
// hue; the rest rotate it (Expressive/Rainbow) or drop chroma (Neutral/
// Monochrome). OKLCH carries chroma into dark mode instead of dialling it down.
const PALETTE_MODELS: PaletteModel[] = [
    PaletteModel.M3TonalSpot, PaletteModel.M3Vibrant, PaletteModel.M3Expressive,
    PaletteModel.Neutral, PaletteModel.Monochrome, PaletteModel.Oklch, PaletteModel.MaterialKolor,
]

function paletteModelLabel(model: PaletteModel): string {
    if (model === PaletteModel.M3TonalSpot) return "Tonal spot"
    if (model === PaletteModel.M3Vibrant) return "Vibrant"
    if (model === PaletteModel.M3Expressive) return "Expressive"
    if (model === PaletteModel.Neutral) return "Neutral"
    if (model === PaletteModel.Monochrome) return "Monochrome"
    if (model === PaletteModel.Oklch) return "OKLCH"
    if (model === PaletteModel.MaterialKolor) return "Rainbow"
    return "Tonal spot"
}

/** L3 rubric axes, in the same order the a2ui-browser's Judge tab shows them. */
const AXES_L3: AestheticAxis[] = [
    AestheticAxis.HIERARCHY, AestheticAxis.AFFORDANCE, AestheticAxis.FIT, AestheticAxis.COLOR
]

// a2ui-browser aesthetics palette (light surface, dark text).
const COLOR_TEXT: Color = Color.create(0x2C3E50)
const COLOR_HINT: Color = Color.create(0x7F8C8D)
const COLOR_GOOD: Color = Color.create(0x27AE60)
const COLOR_OK: Color = Color.create(0xF39C12)
const COLOR_BAD: Color = Color.create(0xC0392B)
const COLOR_MUTED: Color = Color.create(0x95A5A6)
const COLOR_TRACK: Color = Color.create(0xE5E8E8)
const COLOR_TAB_TRACK: Color = Color.create(0x1B2631)
const COLOR_DIRECTIVE: Color = Color.create(0x5D6D7E)
const COLOR_PANEL_BG: Color = Color.create(0xF4F6F7)

const BAR_MAX: int = 110

/** Filled rounded-square "stop" glyph for the Cancel action. */
const STOP_ICON = 'M8 4h8c2.21 0 4 1.79 4 4v8c0 2.21-1.79 4-4 4H8c-2.21 0-4-1.79-4-4V8c0-2.21 1.79-4 4-4z'

function scoreColor(score: double): Color {
    if (score < 0) return COLOR_MUTED
    if (score >= 0.85) return COLOR_GOOD
    if (score >= 0.6) return COLOR_OK
    return COLOR_BAD
}

function scoreLabel(score: double): string {
    if (score < 0) return "—"
    const value: double = score
    return value.toFixed(2)
}

/**
 * Judge wiring: the panel's model/key/endpoint when a key is set, else env.
 *
 * The token budget is raised well above the shared default: reasoning models
 * (deepseek-flash) spend part of it on a thinking block, and a screen with
 * many findings then runs out mid-object — the reply comes back as truncated
 * JSON and L3 reports a parse failure instead of a verdict.
 */
function judgeConfigFrom(model: string, apiKey: string, endpoint: string): VisionJudgeConfig | undefined {
    const config = visionJudgeConfigFromValues(model, apiKey, endpoint) ?? visionJudgeConfigFromEnv()
    if (config !== undefined) {
        config.maxTokens = 32768
    }
    return config
}

/**
 * Capture the settled screen and run the full cascade on a background task.
 * `onStarted` fires once the frame and tree are captured (before the possibly
 * slow assess) so the caller can show a "Measuring…" overlay without it being
 * part of the capture; `onResult` delivers the report or the error text.
 */
export function measureAesthetics(
    app: ApplicationContext,
    profile: AestheticProfileId,
    model: string,
    apiKey: string,
    endpoint: string,
    runL2: boolean,
    runL3: boolean,
    onStarted: () => void,
    onResult: (report: JudgementReport | undefined, error: string) => void
): void {
    const config = new CascadeConfig()
    config.profile = profile
    config.judge = judgeConfigFrom(model, apiKey, endpoint)
    config.runL2 = runL2
    config.runL3 = runL3
    // Always run L3 even when an L0 geometry gate trips — a local hard failure
    // is still worth the remote judge's opinion, not a reason to skip it.
    config.ignoreGates = true

    const control = app.getApplicationControl()
    const input = new CascadeInput("deal-ui")
    input.intent = "a DEAL UI screen"

    // Scope the judgement to the rendered DEAL UI subtree: it must cover the
    // view the .dealui describes, not the player's toolbar and window chrome
    // around it — those read as empty space and produce false L0/L3 warnings.
    const root = control.getRootComponentNode()
    const scope = root !== undefined ? collectCaseScope(root, DEAL_UI_SURFACE_ID) : undefined
    if (scope !== undefined) {
        input.boxes = scope.boxes
        input.screenW = scope.screenW
        input.screenH = scope.screenH
    }

    control.getFrameDataThen((frame: FrameData | undefined, _semantics: string | undefined) => {
        if (frame !== undefined) {
            const png = frame.toPNG()
            const full = pixelFrameFromPng(png)
            png.close()
            if (full !== undefined) {
                // Crop the capture to the surface's on-screen rect so the judge
                // sees the same region the boxes describe.
                const cropped = scope !== undefined
                    ? cropPixelFrame(full, scope.windowRect[0].toInt(), scope.windowRect[1].toInt(),
                        scope.windowRect[2].toInt(), scope.windowRect[3].toInt())
                    : undefined
                if (cropped !== undefined) {
                    input.frame = cropped
                    input.jpegBase64 = jpegBase64OfFrame(cropped)
                    input.screenW = cropped.width.toDouble()
                    input.screenH = cropped.height.toDouble()
                    if (cropped !== full) full.rgba.close()
                } else {
                    // No scope, or an empty intersection: judge the whole frame.
                    input.frame = full
                    input.jpegBase64 = jpegBase64OfFrame(full)
                    input.screenW = full.width.toDouble()
                    input.screenH = full.height.toDouble()
                }
            }
        }
        const cascade = new AestheticsCascade(app.getHttpClient(), config)
        app.getDispatcher().setTimeoutAsync(async (): Promise<void> => {
            onStarted()
            try {
                onResult(await cascade.assess(input), "")
            } catch (e) {
                onResult(undefined, e.message)
            } finally {
                cascade.dispose()
                const frameBuffer = input.frame
                if (frameBuffer !== undefined) {
                    frameBuffer.rgba.close()
                }
            }
        }, 0)
    })
}

/**
 * Compact layer footer, e.g. "L0 ran   L1 ran   L2 idle   L3 ran". A skipped
 * layer reads as "idle" — a local measure deliberately does not run the
 * on-demand L3 judge, and that is not a failure. The Remote tab names the
 * precise reason.
 */
function layerStatusLine(report: JudgementReport): string {
    let status = ""
    const names: string[] = ["l0", "l1", "l2", "l3"]
    for (let i = 0; i < names.length; i++) {
        const layer = report.layers.get(names[i])
        if (layer === undefined) continue
        let state = "?"
        if (layer === "ran") {
            state = "ran"
        } else if (layer.startsWith("skipped")) {
            state = "idle"
        } else {
            state = "fail"
        }
        status += names[i].toUpperCase() + " " + state + "   "
    }
    return status.trim()
}

// --- Shared building blocks (a2ui-browser idioms) ---------------------------

@memo
function ScoreBar(value: double, width: int, height: int): void {
    Container({
        width: width,
        height: height,
        backgroundColor: COLOR_TRACK,
        alignment: Alignment.StartCenter,
        corners: roundedCorners(3),
    }) {
        if (value >= 0) {
            Container({
                width: (value * width.toDouble()).toInt(),
                height: height,
                backgroundColor: scoreColor(value),
                corners: roundedCorners(3),
            })
        }
    }
}

/** Profile selector — a closed row that expands a checklist (the a2ui-browser
 *  ModelDropdown idiom), so four profiles occupy a single compact line. */
@memo
function ProfileDropdown(profile: MutableState<AestheticProfileId>): void {
    const expanded = rememberMutableState<boolean>(false)
    Column({
        heightPolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Stretched,
        backgroundColor: Color.White,
        corners: roundedCorners(8),
        padding: indents(12, 8),
        stroke: stroke(1, COLOR_TRACK),
    }) {
        Row({
            contentGap: 8,
            heightPolicy: SizePolicy.Wrapped,
            backgroundColor: Color.Transparent,
            onClick: (): void => { expanded.value = !expanded.value },
        }) {
            Text(getAestheticProfile(profile.value).label + "  ▾", { fontSize: 13, color: COLOR_TEXT })
        }
        AnimatedVisibility(expanded.value, {
            clippable: true,
            animateHeight: true,
            disposeOnHide: true,
        }) {
            Column({ contentGap: 0, heightPolicy: SizePolicy.Wrapped, backgroundColor: Color.Transparent }) {
                RepeatByArray(PROFILE_IDS,
                    (id: AestheticProfileId, _i: int): int => toCallsiteID("p:" + id.toString()),
                    (id: AestheticProfileId, _i: int): void => {
                        Row({
                            contentGap: 12,
                            heightPolicy: SizePolicy.Wrapped,
                            backgroundColor: Color.Transparent,
                            padding: indents(4, 8),
                            onClick: (): void => { profile.value = id; expanded.value = false },
                        }) {
                            CheckBox(profile.value === id)
                            Text(getAestheticProfile(id).label, { fontSize: 12, color: COLOR_TEXT })
                        }
                    })
            }
        }
    }
}

/** Palette-model selector — the same expand-a-checklist idiom as
 *  ProfileDropdown, so the seven schemes occupy a single compact line. */
@memo
function PaletteDropdown(model: MutableState<PaletteModel>): void {
    const expanded = rememberMutableState<boolean>(false)
    Column({
        heightPolicy: SizePolicy.Wrapped,
        widthPolicy: SizePolicy.Stretched,
        backgroundColor: Color.White,
        corners: roundedCorners(8),
        padding: indents(12, 8),
        stroke: stroke(1, COLOR_TRACK),
    }) {
        Row({
            contentGap: 8,
            heightPolicy: SizePolicy.Wrapped,
            backgroundColor: Color.Transparent,
            onClick: (): void => { expanded.value = !expanded.value },
        }) {
            Text("Colors: " + paletteModelLabel(model.value) + "  ▾", { fontSize: 13, color: COLOR_TEXT })
        }
        AnimatedVisibility(expanded.value, {
            clippable: true,
            animateHeight: true,
            disposeOnHide: true,
        }) {
            Column({ contentGap: 0, heightPolicy: SizePolicy.Wrapped, backgroundColor: Color.Transparent }) {
                RepeatByArray(PALETTE_MODELS,
                    (m: PaletteModel, _i: int): int => toCallsiteID("pm:" + m.toString()),
                    (m: PaletteModel, _i: int): void => {
                        Row({
                            contentGap: 12,
                            heightPolicy: SizePolicy.Wrapped,
                            backgroundColor: Color.Transparent,
                            padding: indents(4, 8),
                            onClick: (): void => { model.value = m; expanded.value = false },
                        }) {
                            CheckBox(model.value === m)
                            Text(paletteModelLabel(m), { fontSize: 12, color: COLOR_TEXT })
                        }
                    })
            }
        }
    }
}

/** A tab chip on the recessed dark strip. */
@memo
function TabChip(label: string, selected: boolean, onSelect: (event: PointerEvent) => void): void {
    Row({
        heightPolicy: SizePolicy.Wrapped,
        contentAlignment: Alignment.Center,
        backgroundColor: selected ? COLOR_GOOD : Color.Transparent,
        corners: roundedCorners(6),
        padding: indents(14, 6),
        onClick: onSelect,
    }) {
        Text(label, {
            fontSize: 13,
            fontStyle: selected ? FontStyle.BOLD : FontStyle.NORMAL,
            color: selected ? Color.White : Color.rgb(205, 210, 215),
        })
    }
}

/** A labelled metric: name, score bar, and value (JudgeVerdictView's row). */
@memo
function MetricRow(label: string, value: double): void {
    Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 10, contentAlignment: Alignment.StartCenter }) {
        Text(label, { fontSize: 13, color: COLOR_TEXT, width: 92 })
        ScoreBar(value, BAR_MAX, 8)
        Text(scoreLabel(value), { fontSize: 13, fontStyle: FontStyle.BOLD, color: scoreColor(value) })
    }
}

/** A labelled text input (a2ui-browser's SettingsField idiom). */
@memo
function ConfigField(label: string, field: TextFieldState): void {
    Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 4, widthPolicy: SizePolicy.Stretched }) {
        Text(label, { fontSize: 12, fontStyle: FontStyle.BOLD, color: COLOR_TEXT })
        TextField(field, {
            color: Color.White,
            foreground: COLOR_TEXT,
            placeholderTextStyle: { foreground: COLOR_HINT } as TextStyle,
            corners: roundedCorners(8),
            height: 38,
            stroke: stroke(1, COLOR_TRACK),
        })
    }
}

// --- Tab contents ------------------------------------------------------------

@memo
function TabContent(report: JudgementReport | undefined, tab: int, judgingRemote: boolean): void {
    const rep = report
    if (rep === undefined) {
        Text("No report yet.", { fontSize: 13, color: COLOR_HINT })
        return
    }
    if (tab === 0) {
        L0Tab(rep)
    } else if (tab === 1) {
        LocalTab(rep)
    } else {
        RemoteTab(rep, judgingRemote)
    }
}

@memo
function L0Tab(rep: JudgementReport): void {
    const violations = rep.violations
    if (violations.length === 0) {
        Text("L0 geometry: no violations.", { fontSize: 13, color: COLOR_GOOD })
        return
    }
    RepeatByArray(violations,
        (v: AestheticViolation, i: int): int => toCallsiteID("v:" + i.toString() + ":" + v.rule),
        (v: AestheticViolation, _i: int): void => {
            Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 2, contentAlignment: Alignment.StartTop, padding: indents(0, 4) }) {
                Text(v.rule, { fontSize: 13, fontStyle: FontStyle.BOLD, color: COLOR_TEXT })
                Text(v.directive, { fontSize: 12, color: COLOR_DIRECTIVE, oneline: false })
            }
        })
}

@memo
function LocalTab(rep: JudgementReport): void {
    Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 10 }) {
        MetricRow("coverage", rep.coverage)
        MetricRow("saturation", rep.meanSaturation)
        MetricRow("neural prior", rep.neuralPrior)
    }
}

@memo
function RemoteTab(rep: JudgementReport, judgingRemote: boolean): void {
    if (judgingRemote) {
        Text("Judging with the remote vision model… (Cancel stops the wait)", { fontSize: 13, color: COLOR_HINT, oneline: false, padding: indents(0, 4) })
        return
    }
    Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 8 }) {
        RepeatByArray(AXES_L3,
            (axis: AestheticAxis, _i: int): int => toCallsiteID("axis:" + axis.toString()),
            (axis: AestheticAxis, _i: int): void => {
                MetricRow(axisName(axis), rep.scoreFor(axis))
            })
        RepeatByArray(rep.judgeFindings,
            (f: JudgeFinding, i: int): int => toCallsiteID("f:" + i.toString() + ":" + f.rule),
            (f: JudgeFinding, _i: int): void => {
                Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 8, contentAlignment: Alignment.StartTop, padding: indents(0, 4) }) {
                    Row({
                        width: 52,
                        height: 16,
                        contentAlignment: Alignment.Center,
                        backgroundColor: f.severity === AestheticSeverity.GATE ? COLOR_BAD : COLOR_OK,
                        corners: roundedCorners(3),
                    }) {
                        Text("judge", { fontSize: 10, color: Color.White })
                    }
                    Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 1, contentAlignment: Alignment.StartTop }) {
                        Text(axisName(f.axis) + " · " + (f.id.length > 0 ? f.id : "screen"), { fontSize: 12, fontStyle: FontStyle.BOLD, color: COLOR_TEXT })
                        Text(f.directive, { fontSize: 12, color: COLOR_DIRECTIVE, oneline: false })
                    }
                }
            })
        if (rep.judgeSummary.length > 0) {
            Text(rep.judgeSummary, { fontSize: 12, color: COLOR_MUTED, oneline: false })
        } else {
            const l3 = rep.layers.get("l3")
            if (l3 === undefined || l3 === "ran") {
                Text("L3 judge ran but produced no summary.", { fontSize: 12, color: COLOR_HINT })
            } else if (l3.startsWith("skipped")) {
                Text("L3 judge skipped: " + l3, { fontSize: 12, color: COLOR_HINT, oneline: false })
            } else {
                Text("L3 judge failed: " + l3, { fontSize: 12, color: COLOR_BAD, oneline: false })
            }
        }
    }
}

// --- Overlay -----------------------------------------------------------------

/**
 * Tabbed report overlay + LLM config. L0 = geometry, Local = L1/L2 pixels +
 * neural prior, Remote = L3 vision judge. Rendered as a modal layer whenever
 * `show` is true; all report/config state is owned by the caller so it
 * survives the panel being opened and closed.
 */
@memo
export function AestheticsPanel(
    report: MutableState<JudgementReport | undefined>,
    error: MutableState<string>,
    measuring: MutableState<boolean>,
    judgingRemote: MutableState<boolean>,
    runL2: MutableState<boolean>,
    model: MutableState<string>,
    apiKey: MutableState<string>,
    endpoint: MutableState<string>,
    profile: MutableState<AestheticProfileId>,
    textModel: MutableState<string>,
    textEndpoint: MutableState<string>,
    paletteModel: MutableState<PaletteModel>,
    show: MutableState<boolean>,
    tab: MutableState<int>,
    onMeasure: (event: PointerEvent) => void,
    onJudgeRemote: () => void,
    onCancel: (event: PointerEvent) => void,
): void {
    const showSettings = rememberMutableState<boolean>(false)
    const scrollAdapter = rememberScrollAdapter()
    const modelField = rememberTextFieldState(model.value)
    const apiKeyField = rememberTextFieldState(apiKey.value)
    const endpointField = rememberTextFieldState(endpoint.value)
    const textModelField = rememberTextFieldState(textModel.value)
    const textEndpointField = rememberTextFieldState(textEndpoint.value)

    Layer({ modal: true, orderType: OrderType.OnTop }) {
        Container({
            sizePolicy: SizePolicy.Stretched,
            backgroundColor: Color.Black.withAlpha(180),
            corners: roundedCorners(36),
            clippable: true,
            padding: indents(14),
        }) {
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                backgroundColor: COLOR_PANEL_BG,
                corners: roundedCorners(16),
                padding: indents(16),
            }) {
                Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 10, contentAlignment: Alignment.StartCenter }) {
                    Text("Aesthetics", { fontSize: 20, fontStyle: FontStyle.BOLD, color: COLOR_TEXT })
                    Text("L0 · L1/L2 · L3 judge", { fontSize: 12, color: COLOR_HINT })
                    HorizontalGlue()
                    if (measuring.value || judgingRemote.value) {
                        Container({
                            backgroundColor: Color.Transparent,
                            width: 32,
                            height: 32,
                            alignment: Alignment.Center,
                            corners: RoundedCorners.Circle,
                            onClick: onCancel,
                        }) {
                            ImageByPathSVG(STOP_ICON, {
                                foreground: COLOR_BAD,
                                width: 18,
                                height: 18,
                            })
                        }
                    }
                    Container({
                        backgroundColor: Color.Transparent,
                        width: 32,
                        height: 32,
                        alignment: Alignment.Center,
                        corners: RoundedCorners.Circle,
                        onClick: (): void => {
                            const rep = report.value
                            if (rep !== undefined) {
                                systemClipboard().setText(judgementToJSON(rep))
                            }
                        },
                    }) {
                        ImageByPathSVG(SvgIcons.Copy, {
                            foreground: COLOR_TEXT,
                            width: 16,
                            height: 16,
                        })
                    }
                    Container({
                        backgroundColor: Color.Transparent,
                        width: 32,
                        height: 32,
                        alignment: Alignment.Center,
                        corners: RoundedCorners.Circle,
                        onClick: (): void => { show.value = false },
                    }) {
                        ImageByPathSVG(SvgIcons.CloseButton, {
                            foreground: COLOR_TEXT,
                            width: 18,
                            height: 18,
                        })
                    }
                }

                // Tab strip stays outside the scroll container: a Scrollable
                // swallows the tap gestures, so chips inside it are not clickable.
                Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 8, backgroundColor: COLOR_TAB_TRACK, corners: roundedCorners(8), padding: indents(4), widthPolicy: SizePolicy.Stretched }) {
                    TabChip("L0", tab.value === 0, (): void => { tab.value = 0 })
                    TabChip("Local", tab.value === 1, (): void => { tab.value = 1 })
                    TabChip("Remote", tab.value === 2, (): void => { tab.value = 2; onJudgeRemote() })
                }

                // Everything below the header lives in one scroll container, so
                // the report, the settings fields and the actions are all reachable
                // on a phone-sized frame; the header (close/copy/cancel) stays pinned.
                Scrollable(scrollAdapter, {
                    orientation: Orientation.Vertical,
                    heightPolicy: SizePolicy.Stretched,
                    widthPolicy: SizePolicy.Stretched,
                    contentAlignment: Alignment.StartTop,
                }) {
                        Column({ heightPolicy: SizePolicy.Wrapped, widthPolicy: SizePolicy.Stretched, contentGap: 6 }) {
                        // Fixed progress slot: the single progress bar for both the local
                        // pass and the remote judge. Reserved so it never reflows the report.
                        Container({
                            height: 14,
                            widthPolicy: SizePolicy.Stretched,
                            alignment: Alignment.StartCenter,
                        }) {
                            if (measuring.value || judgingRemote.value) {
                                ProgressBar(0, { indeterminate: true, height: 4, progressColor: COLOR_GOOD, trackColor: COLOR_TRACK })
                            }
                        }

                        // Composite / status. Every read goes straight to report.value —
                        // extracting it into a local first would hoist `local.composite`
                        // as a stable memo value and the header would never re-render.
                        Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 6, padding: indents(8, 0) }) {
                            if (error.value.length > 0) {
                                Text(error.value, { fontSize: 14, color: COLOR_BAD, oneline: false })
                            } else if (report.value !== undefined) {
                                Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 10, contentAlignment: Alignment.StartCenter }) {
                                    Text("Composite", { fontSize: 14, color: COLOR_TEXT, width: 92 })
                                    ScoreBar(report.value!.composite, 180, 12)
                                    Text(scoreLabel(report.value!.composite), { fontSize: 22, fontStyle: FontStyle.BOLD, color: scoreColor(report.value!.composite) })
                                }
                                Text("Profile " + report.value!.profile, { fontSize: 13, color: COLOR_HINT })
                                Text(layerStatusLine(report.value!), { fontSize: 12, color: COLOR_HINT })
                            } else {
                                Text("Re-measure to assess this screen.", { fontSize: 13, color: COLOR_HINT })
                            }
                        }

                        TabContent(report.value, tab.value, judgingRemote.value)

                        if (showSettings.value) {
                            Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 6, padding: indents(8, 0, 0, 0) }) {
                                ProfileDropdown(profile)
                                Row({
                                    contentGap: 10,
                                    heightPolicy: SizePolicy.Wrapped,
                                    backgroundColor: Color.Transparent,
                                    onClick: (): void => { runL2.value = !runL2.value },
                                }) {
                                    CheckBox(runL2.value)
                                    Text("Local neural prior (L2 · ncnn)", { fontSize: 12, color: COLOR_TEXT })
                                }
                                ConfigField("Vision model", modelField)
                                ConfigField("API key", apiKeyField)
                                ConfigField("Vision endpoint", endpointField)
                                ConfigField("Text model (writes views)", textModelField)
                                ConfigField("Text endpoint", textEndpointField)
                                PaletteDropdown(paletteModel)
                            }
                        }

                        // Actions last, inside the scroll content: the Settings
                        // toggle sits directly above the fields it reveals.
                        Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 8, padding: indents(8, 0, 0, 0) }) {
                            Row({
                                heightPolicy: SizePolicy.Wrapped,
                                contentAlignment: Alignment.Center,
                                backgroundColor: COLOR_TRACK,
                                corners: roundedCorners(8),
                                padding: indents(12, 8),
                                onClick: (): void => { showSettings.value = !showSettings.value },
                            }) {
                                ImageByPathSVG(SvgIcons.Settings, { foreground: COLOR_TEXT, width: 15, height: 15 })
                                Text("Settings", { fontSize: 13, color: COLOR_TEXT })
                            }
                            Row({
                                widthPolicy: SizePolicy.Stretched,
                                height: 40,
                                contentAlignment: Alignment.Center,
                                backgroundColor: COLOR_GOOD,
                                corners: roundedCorners(8),
                                onClick: onMeasure,
                            }) {
                                Text("Re-measure", { fontSize: 14, fontStyle: FontStyle.BOLD, color: Color.White })
                            }
                        }
                    }
                }
            }
        }
    }
}
