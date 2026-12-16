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
import { MutableState, RepeatByArray, rememberMutableState, rememberDisposable, toCallsiteID, scheduleCallback, memoize } from "arkui.incremental.runtime"
import {
    Alignment,
    ApplicationControl,
    ApplicationContext,
    AppEntryLauncher,
    ApplicationEntry,
    applicationEntry,
    ApplicationOptions,
    UserView,
    RunApplication,
    Column,
    Row,
    Text,
    Button,
    Color,
    Scrollable,
    ScrollBar,
    ScrollBarDisplayMode,
    Container,
    Orientation,
    PersistentStorage,
    SizePolicy,
    Settings,
    withTheme,
    getGraspProxyEnv,
    rememberScrollAdapter,
    ScrollAdapter,
    OnPointerDown,
    OnPointerDrag,
    UseStyle,
    indents,
    focusBy,
    rememberFocusState,
    OnAppear,
    IconByPathSVG,
    ZStack,
    roundedCorners,
    stroke,
    systemClipboard,
} from "arktsx.ui"
import { FontStyle, PointerEvent, Cursor, KeyboardEvent, Key, KeyboardModifiers, Platform, OS, FrameData } from "arktsx.graphics"
import { SurfaceState, TickerScheduler } from "arktsx.a2ui"
import {
    AestheticAxis,
    AestheticSeverity,
    AestheticViolation,
    AestheticsCascade,
    AestheticsReport,
    CascadeConfig,
    CascadeInput,
    JudgeFinding,
    JudgementReport,
    VisionJudgeConfig,
    assessCase,
    axisName,
    collectCaseScope,
    cropPixelFrame,
    jpegBase64OfFrame,
    judgementToJSON,
    pixelFrameFromPng,
    reportToJSON,
    visionJudgeConfigFromEnv,
    visionJudgeConfigFromValues
} from "arktsx.aesthetics"
import { HttpClient } from "arktsx.http-client"
import { Libc } from "arktsx.libc"
import { Dispatcher, Process, readFileSync } from "arktsx.io"
import { registerGav1Backend } from "arktsx.video-codec-gav1"
import { BlockingChunkReader, loadCase, CaseLoadResult, QuiesceState, waitQuiescentThen } from "arktsx.a2ui"
import { A2uiBrowserTheme, A2uiStreamHost, StreamSource } from "./streamHost"
import {
    applyHintFixesToMessage,
    buildCaseComponentIndex,
    CaseComponentIndex,
    hintKey,
    isHintExpressible,
    transformCaseMessages,
} from "./hintApply"
import { walkJsonFiles } from "./fileWalker"
import { AestheticsSettingsPage, settingsApiKeyState, settingsEndpointState, settingsModelState, settingsProfile, settingsProfileState, settingsSkipDeleteSurfaceState } from "./settings"

// Mobile samples mode — bundles the sample A2UI pages as app resources.
const SAMPLES_DIR = "assets/McD_SAMPLES"

// Visual-quiescence bounds for the judge capture (harnessCommon.waitQuiescentThen):
// proceed once two consecutive frames are pixel-identical and the semantics are
// stable for at least MIN, giving up after MAX.
const MIN_SETTLE_MS: int = 1000
const MAX_SETTLE_MS: int = 5000

interface SamplePage {
    file: string
    title: string
}

const SAMPLES_PAGES: SamplePage[] = [
    { file: "samples_query_meals_01.json", title: "Query Meals" },
    { file: "samples_query_meals_4x3_01.json", title: "Query Meals 4×3" },
    { file: "samples_query_order_01.json", title: "Query Order" },
    { file: "samples_create_order_01.json", title: "Create Order" },
    { file: "samples_address_01.json", title: "Address" },
    { file: "samples_order_detail_01.json", title: "Order Detail" },
]

function isMobileMode(): boolean {
    return Process.current().getEnv("A2UI_MOBILE") === "1" || Platform.isMobile()
}

const DEFAULT_DIR = "../../../hq-a2ui/A2UIRender/entry/src/main/resources/rawfile"
const REPORT_PATH = "build/a2ui-sweep-report.json"

let caseFiles: string[] = []
let caseBase: string = ""
let statusByRel: Map<string, string> = new Map<string, string>()
let currentSurfaceIds: string[] = []

// Professional color palette for the browser UI.
const COLOR_HEADER: Color = Color.create(0x2C3E50)        // dark slate blue
const COLOR_HEADER_SUB: Color = Color.create(0xBDC3C7)    // muted text on header
const COLOR_ROW_ODD: Color = Color.White
const COLOR_ROW_EVEN: Color = Color.create(0xF4F6F7)      // zebra stripe
const COLOR_SELECTED: Color = Color.create(0xD6EAF8)      // selection highlight
const COLOR_SELECTED_TEXT: Color = Color.create(0x1B4F72) // selected label text
const DIVIDER_WIDTH: int = 5 // draggable divider hit area

/** Draggable divider that resizes adjacent panels. Updates `panelWidth` by
 *  the drag delta. `minWidth` clamps the lower bound. */
@memo
function DraggableDivider(panelWidth: MutableState<int>, minWidth: int): void {
    // Track drag state: startX = pointer x when drag began, startW = panel width then.
    const dragStart = rememberMutableState<int>(0)
    const dragStarted = rememberMutableState<boolean>(false)
    Column({ width: DIVIDER_WIDTH, heightPolicy: SizePolicy.Stretched, backgroundColor: COLOR_DIVIDER }) {
        UseStyle({ cursor: Cursor.ResizeX })
        OnPointerDown((e: PointerEvent): void => {
            dragStart.value = e.x
            dragStarted.value = true
        })
        OnPointerDrag((e: PointerEvent): void => {
            if (!dragStarted.value) return
            const dx: int = e.x - dragStart.value
            const next: int = panelWidth.value + dx
            if (next >= minWidth) {
                panelWidth.value = next
                dragStart.value = e.x
            }
        })
    }
}
const COLOR_JSON_BG: Color = Color.create(0xFAFAFA)       // code panel background
const COLOR_JSON_TEXT: Color = Color.create(0x2C3E50)     // code text
const COLOR_PREVIEW_BG: Color = Color.create(0xF7F8F9)    // preview backdrop

/** Horizontal variant of DraggableDivider: resizes the pane above it by drag delta. */
@memo
function DraggableHDivider(panelHeight: MutableState<int>, minHeight: int): void {
    const dragStart = rememberMutableState<int>(0)
    const dragStarted = rememberMutableState<boolean>(false)
    Row({ height: DIVIDER_WIDTH, widthPolicy: SizePolicy.Stretched, backgroundColor: COLOR_DIVIDER }) {
        UseStyle({ cursor: Cursor.ResizeY })
        OnPointerDown((e: PointerEvent): void => {
            dragStart.value = e.y
            dragStarted.value = true
        })
        OnPointerDrag((e: PointerEvent): void => {
            if (!dragStarted.value) return
            const dy: int = e.y - dragStart.value
            const next: int = panelHeight.value + dy
            if (next >= minHeight) {
                panelHeight.value = next
                dragStart.value = e.y
            }
        })
    }
}

// ---- Aesthetics panel (L0 estimator, see a2ui/lib/aesthetics/) ------------------

const AXES_DISPLAY: string[] = [
    "alignment", "spacing", "contrast", "balance", "density", "typography", "consistency", "churn"
]
const COLOR_AESTH_GOOD: Color = Color.create(0x27AE60)    // green
const COLOR_AESTH_OK: Color = Color.create(0xF39C12)      // amber
const COLOR_AESTH_BAD: Color = Color.create(0xC0392B)     // red
const COLOR_AESTH_MUTED: Color = Color.create(0x95A5A6)   // gray (unassessed)
const COLOR_AESTH_TRACK: Color = Color.create(0xE5E8E8)   // score bar track
const COLOR_TAB_TRACK: Color = Color.create(0x1B2631)     // recessed tab-strip track
const COLOR_AESTH_HINT: Color = Color.create(0x5D6D7E)    // directive text
const BAR_MAX: int = 70                                   // score bar width in px

function scoreColor(score: double): Color {
    if (score < 0) return COLOR_AESTH_MUTED
    if (score >= 0.85) return COLOR_AESTH_GOOD
    if (score >= 0.6) return COLOR_AESTH_OK
    return COLOR_AESTH_BAD
}

function scoreLabel(score: double): string {
    if (score < 0) return "—"
    const n: number = score
    return n.toFixed(2)
}

/** Last path segment of a component id: "Root/Window[0]/Text[3]" -> "Text[3]". */
function lastSegment(id: string): string {
    const slash = id.lastIndexOf("/")
    return slash >= 0 ? id.substring(slash + 1) : id
}

/**
 * Judge wiring for the cascade: the settings page's model/key/endpoint when
 * a key is set there, else the environment. Undefined leaves the cascade
 * unconfigured, which it reports as an L3 skip rather than an error.
 */
function judgeConfigFromSettings(storage: PersistentStorage): VisionJudgeConfig | undefined {
    const fromSettings = visionJudgeConfigFromValues(
        settingsModelState(storage).value,
        settingsApiKeyState(storage).value,
        settingsEndpointState(storage).value)
    if (fromSettings !== undefined) return fromSettings
    return visionJudgeConfigFromEnv()
}


/**
 * Run the full aesthetics cascade (L0 tree + L1 pixels + L3 vision judge) on
 * the settled case and publish the merged judgement. The frame is captured via
 * getFrameDataThen and cropped to the case's own on-screen rect so the judge
 * sees the case preview, not the browser chrome around it. L3 needs a vision
 * model in the environment; without one the cascade still runs L0/L1 and the
 * layer statuses say why L3 was skipped.
 */
function judgeSettledCase(
    control: ApplicationControl,
    dispatcher: Dispatcher,
    httpClient: HttpClient,
    storage: PersistentStorage,
    judgeModelNoteState: MutableState<string>,
    epochState: MutableState<int>,
    judgementState: MutableState<JudgementReport | undefined>,
    judgeNoteState: MutableState<string>,
    caseIndexState: MutableState<CaseComponentIndex | undefined>,
    screenId: string,
    epoch: int
): void {
    judgementState.value = undefined
    judgeNoteState.value = "judging…"
    // Network-loaded images arrive late: capturing right after the message
    // drain sends the judge a half-painted screen. Wait for visual quiescence
    // (the sweep's settle discipline: two consecutive identical frames plus a
    // stable semantics string) before the judging capture.
    const quiesce: QuiesceState = { lastDigest: 0, lastSem: "" }
    waitQuiescentThen(control, dispatcher, quiesce, () => {
        judgeCapture(control, dispatcher, httpClient, storage, judgeModelNoteState, epochState, judgementState, judgeNoteState, caseIndexState, screenId, epoch)
    }, 0, MIN_SETTLE_MS, MAX_SETTLE_MS)
}

function judgeCapture(
    control: ApplicationControl,
    dispatcher: Dispatcher,
    httpClient: HttpClient,
    storage: PersistentStorage,
    judgeModelNoteState: MutableState<string>,
    epochState: MutableState<int>,
    judgementState: MutableState<JudgementReport | undefined>,
    judgeNoteState: MutableState<string>,
    caseIndexState: MutableState<CaseComponentIndex | undefined>,
    screenId: string,
    epoch: int
): void {
    control.getFrameDataThen((frame: FrameData | undefined, _sem: string | undefined) => {
        if (epoch !== epochState.value) return // superseded by a newer selection
        const root = control.getRootComponentNode()
        if (root === undefined) {
            judgeNoteState.value = "no root node"
            return
        }
        const scope = collectCaseScope(root, "root")
        const input = new CascadeInput(screenId)
        if (scope !== undefined) {
            input.boxes = scope.boxes
            input.screenW = scope.screenW
            input.screenH = scope.screenH
        }
        if (frame !== undefined && scope !== undefined) {
            const png = frame.toPNG()
            const full = pixelFrameFromPng(png)
            png.close()
            if (full !== undefined) {
                const rect = scope.windowRect
                const cropped = cropPixelFrame(
                    full, rect[0].toInt(), rect[1].toInt(), rect[2].toInt(), rect[3].toInt())
                if (cropped !== undefined) {
                    input.frame = cropped
                    input.jpegBase64 = jpegBase64OfFrame(cropped)
                    input.screenW = cropped.width.toDouble()
                    input.screenH = cropped.height.toDouble()
                    // The crop is either a fresh buffer (release the source now)
                    // or `full` itself on a full-cover rect (released after assess).
                    if (cropped !== full) full.rgba.close()
                } else {
                    // Empty intersection: the crop never happened — release the source.
                    full.rgba.close()
                }
            }
        }
        const caseIndex = caseIndexState.value
        if (caseIndex !== undefined) {
            for (const id of caseIndex.byId.keys()) input.componentIds.push(id)
        }
        const config = new CascadeConfig()
        config.profile = settingsProfile(storage)
        config.judge = judgeConfigFromSettings(storage)
        // Gates annotate a screen; they must not short-circuit the cascade. The
        // browser always wants the L2 (and L3) verdict, so a screen that trips
        // an L0/L1 gate is still scored by the expensive layers.
        config.ignoreGates = true
        config.l2ParamPath = Process.current().getEnv("AESTHETICS_L2_PARAM")
        config.l2BinPath = Process.current().getEnv("AESTHETICS_L2_BIN")
        const judgeConfigUsed = config.judge
        judgeModelNoteState.value = judgeConfigUsed === undefined ? "" : judgeConfigUsed.model
        const cascade = new AestheticsCascade(httpClient, config)
        dispatcher.setTimeoutAsync(async (): Promise<void> => {
            try {
                const judgement = await cascade.assess(input)
                if (epoch !== epochState.value) return
                judgementState.value = judgement
                judgeNoteState.value = ""
                console.log("[A2UI-BROWSER] judge: " + screenId +
                    " profile=" + judgement.profile +
                    " composite=" + scoreLabel(judgement.composite) +
                    " findings=" + judgement.judgeFindings.length.toString() +
                    " gates=" + judgement.gatesTripped.length.toString() +
                    " [" + layerStatusLine(judgement) + "]")
            } catch (e) {
                if (epoch !== epochState.value) return
                judgeNoteState.value = "judge failed: " + e
            } finally {
                // The cascade's scorer is ncnn-backed when L2 is wired, and the
                // PixelFrame buffer is _Malloc'd (no finalizer) — both must be
                // released on every exit path, success or superseded.
                cascade.dispose()
                const frame = input.frame
                if (frame !== undefined) frame.rgba.close()
            }
        }, 0)
    })
}

/**
 * Assess the settled screen after the case's messages drained. `epochState`
 * guards against stale callbacks when the user picks another file mid-drain:
 * only the newest epoch's callback may write the report state.
 */
function scheduleAestheticsAssessment(
    control: ApplicationControl,
    dispatcher: Dispatcher,
    source: StreamSource,
    epochState: MutableState<int>,
    reportState: MutableState<AestheticsReport | undefined>,
    noteState: MutableState<string>,
    judgementState: MutableState<JudgementReport | undefined>,
    judgeNoteState: MutableState<string>,
    judgeModelNoteState: MutableState<string>,
    caseIndexState: MutableState<CaseComponentIndex | undefined>,
    httpClient: HttpClient,
    storage: PersistentStorage,
    screenId: string
): void {
    const epoch = epochState.value + 1
    epochState.value = epoch
    reportState.value = undefined
    noteState.value = "assessing…"
    judgementState.value = undefined
    judgeNoteState.value = ""
    // Boot-time first layout can lag the message drain by a second or more
    // (surface + font + theme init); the drainThenAssess ladder polls past it.
    drainThenAssess(control, dispatcher, source, epochState, reportState, noteState, judgementState, judgeNoteState, judgeModelNoteState, caseIndexState, httpClient, storage, screenId, epoch, 20)
}

function drainThenAssess(
    control: ApplicationControl,
    dispatcher: Dispatcher,
    source: StreamSource,
    epochState: MutableState<int>,
    reportState: MutableState<AestheticsReport | undefined>,
    noteState: MutableState<string>,
    judgementState: MutableState<JudgementReport | undefined>,
    judgeNoteState: MutableState<string>,
    judgeModelNoteState: MutableState<string>,
    caseIndexState: MutableState<CaseComponentIndex | undefined>,
    httpClient: HttpClient,
    storage: PersistentStorage,
    screenId: string,
    epoch: int,
    retries: int
): void {
    dispatcher.setTimeout(() => {
        if (epoch !== epochState.value) return // superseded by a newer selection
        if (!source.reader.isDrained()) {
            drainThenAssess(control, dispatcher, source, epochState, reportState, noteState, judgementState, judgeNoteState, judgeModelNoteState, caseIndexState, httpClient, storage, screenId, epoch, retries)
            return
        }
        // All case messages are consumed. getFrameDataThen would be the exact
        // settle primitive, but it only fires when the harness requests a
        // frame (test mode) — the interactive loop never produces one on its
        // own. After drain + this delay the tree on the main thread IS the
        // settled tree — read it directly. The state writes below land fine
        // from this worker: the setter marks the states dirty and the
        // interactive loop's updateStateManager() pass (every ~16 ms tick)
        // recomputes the subscribed content-lambda scopes.
        const root = control.getRootComponentNode()
        if (root === undefined) {
            noteState.value = "no root node"
            return
        }
        // Scope to the case's own subtree: the browser chrome (file list,
        // JSON panel) around the preview would otherwise dominate the scores.
        const report = assessCase(root, "root", screenId, [])
        if (report === undefined) {
            noteState.value = "nothing to measure"
            return
        }
        const visibleNodes = report.stats.get("visibleNodes")
        if (retries > 0 && (visibleNodes === undefined || visibleNodes === 0)) {
            // Boot-time race: the first case's layout can lag its message
            // drain — wait longer and try again before publishing an empty report.
            drainThenAssess(control, dispatcher, source, epochState, reportState, noteState, judgementState, judgeNoteState, judgeModelNoteState, caseIndexState, httpClient, storage, screenId, epoch, retries - 1)
            return
        }
        reportState.value = report
        noteState.value = ""
        const nodes = report.stats.get("visibleNodes")
        console.log("[A2UI-BROWSER] aesthetics: " + report.screenId +
            " nodes=" + (nodes === undefined ? "?" : nodes.toString()) +
            " align=" + scoreLabel(report.scoreFor(AestheticAxis.ALIGNMENT)) +
            " spacing=" + scoreLabel(report.scoreFor(AestheticAxis.SPACING)) +
            " contrast=" + scoreLabel(report.scoreFor(AestheticAxis.CONTRAST)) +
            " balance=" + scoreLabel(report.scoreFor(AestheticAxis.BALANCE)) +
            " density=" + scoreLabel(report.scoreFor(AestheticAxis.DENSITY)) +
            " violations=" + report.violations.length.toString())
        judgeSettledCase(control, dispatcher, httpClient, storage, judgeModelNoteState, epochState, judgementState, judgeNoteState, caseIndexState, screenId, epoch)
    }, 150)
}

/** Bottom pane of the JSON column: axis scores + violation directive hints. */
@memo
function AestheticsPanel(
    reportState: MutableState<AestheticsReport | undefined>,
    noteState: MutableState<string>,
    scrollAdapter: ScrollAdapter,
    hintApplied: MutableState<Map<string, AestheticViolation>>,
    caseIndexState: MutableState<CaseComponentIndex | undefined>,
    onToggleHint: (v: AestheticViolation) => void,
    judgementState: MutableState<JudgementReport | undefined>,
    judgeNoteState: MutableState<string>,
    judgeModelNoteState: MutableState<string>,
    judgeScrollAdapter: ScrollAdapter,
    onRejudge: () => void
): void {
    // Tabs keep judge attribution clear — we have three: L0 (tree geometry),
    // Local (L1 pixels + L2 neural prior), Remote (L3 vision judge).
    const activeTab = rememberMutableState<int>(0)
    // Only state OBJECTS in the outer scope — .value is read inside the
    // content lambdas below so their scopes subscribe to the states; reading
    // it here would freeze the initial snapshot and the pane would never
    // re-render (Coding Standards: ".value only inside content lambdas").
    Column({ heightPolicy: SizePolicy.Stretched, backgroundColor: COLOR_JSON_BG }) {
        // Two header rows: title+note on top, tabs+re-judge below. One row
        // overflows the pane width and squeezes the chips into vertical text.
        Row({
            contentAlignment: Alignment.StartCenter,
            contentGap: 6,
            heightPolicy: SizePolicy.Wrapped,
            backgroundColor: COLOR_HEADER,
        }) {
            Text("Aesthetics", { fontSize: 11, fontStyle: FontStyle.BOLD, color: Color.White })
            if (noteState.value.length > 0) {
                Text(noteState.value, { fontSize: 10, color: COLOR_HEADER_SUB, oneline: true })
            } else if (reportState.value !== undefined) {
                Text(
                    reportState.value!.screenId + " · " + reportState.value!.violations.length.toString() +
                        (reportState.value!.violations.length === 1 ? " hint" : " hints"),
                    { fontSize: 10, color: COLOR_HEADER_SUB, oneline: true }
                )
            }
        }
        Row({
            contentAlignment: Alignment.StartCenter,
            contentGap: 10,
            heightPolicy: SizePolicy.Wrapped,
            backgroundColor: COLOR_HEADER,
            padding: indents(6, 0, 6, 4),
        }) {
            // Segmented tab strip: active segment inverts (light fill, dark
            // text); inactive stays recessed into the darker track.
            Row({
                heightPolicy: SizePolicy.Wrapped,
                contentGap: 2,
                backgroundColor: COLOR_TAB_TRACK,
                corners: roundedCorners(6),
                padding: indents(2, 2),
            }) {
                Row({
                    width: 30, height: 15,
                    contentAlignment: Alignment.Center,
                    backgroundColor: activeTab.value === 0 ? Color.White : Color.Transparent,
                    corners: roundedCorners(4),
                    onClick: () => { activeTab.value = 0 },
                }) {
                    Text("L0", {
                        fontSize: 9,
                        fontStyle: activeTab.value === 0 ? FontStyle.BOLD : FontStyle.NORMAL,
                        color: activeTab.value === 0 ? COLOR_HEADER : COLOR_HEADER_SUB,
                    })
                }
                Row({
                    width: 44, height: 15,
                    contentAlignment: Alignment.Center,
                    backgroundColor: activeTab.value === 1 ? Color.White : Color.Transparent,
                    corners: roundedCorners(4),
                    onClick: () => { activeTab.value = 1 },
                }) {
                    Text("Local", {
                        fontSize: 9,
                        fontStyle: activeTab.value === 1 ? FontStyle.BOLD : FontStyle.NORMAL,
                        color: activeTab.value === 1 ? COLOR_HEADER : COLOR_HEADER_SUB,
                    })
                }
                Row({
                    width: 52, height: 15,
                    contentAlignment: Alignment.Center,
                    backgroundColor: activeTab.value === 2 ? Color.White : Color.Transparent,
                    corners: roundedCorners(4),
                    onClick: () => { activeTab.value = 2 },
                }) {
                    Text("Remote", {
                        fontSize: 9,
                        fontStyle: activeTab.value === 2 ? FontStyle.BOLD : FontStyle.NORMAL,
                        color: activeTab.value === 2 ? COLOR_HEADER : COLOR_HEADER_SUB,
                    })
                }
            }
            // Outlined actions, visually distinct from the tab strip.
            Row({
                width: 44, height: 19,
                contentAlignment: Alignment.Center,
                color: Color.Transparent,
                stroke: stroke(1, COLOR_HEADER_SUB),
                corners: roundedCorners(6),
                onClick: () => {
                    // Full cascade judgement when present, else the L0 report.
                    const judgement = judgementState.value
                    const report = reportState.value
                    if (judgement !== undefined) {
                        systemClipboard().setText(judgementToJSON(judgement))
                    } else if (report !== undefined) {
                        systemClipboard().setText(reportToJSON(report))
                    }
                },
            }) {
                Text("Copy", { fontSize: 9, color: Color.White })
            }
            // Tall cases scroll: the judge only sees the visible part, so let the
            // user scroll to a region and re-judge exactly that viewport.
            Row({
                width: 62, height: 19,
                contentAlignment: Alignment.Center,
                color: Color.Transparent,
                stroke: stroke(1, COLOR_HEADER_SUB),
                corners: roundedCorners(6),
                onClick: () => { onRejudge() },
            }) {
                Text("Re-judge", { fontSize: 9, color: Color.White })
            }
        }
        if (reportState.value === undefined) {
            Container({ sizePolicy: SizePolicy.Stretched, alignment: Alignment.StartTop, padding: indents(8, 8) }) {
                Text(
                    noteState.value.length > 0 ? noteState.value : "select a case to assess",
                    { fontSize: 12, color: COLOR_AESTH_MUTED }
                )
            }
        } else if (activeTab.value === 0) {
            AestheticsReportView(
                reportState.value!, scrollAdapter,
                hintApplied, caseIndexState, onToggleHint)
        } else if (activeTab.value === 1) {
            LocalJudgeTabView(judgementState, judgeScrollAdapter)
        } else {
            JudgeTabView(judgementState, judgeNoteState, judgeModelNoteState, judgeScrollAdapter)
        }
    }
}

/** L1 pixel rules unique to the raster layer — density-band/empty-screen also
 *  exist tree-side, so they stay attributed to L0 where the fix is addressable. */
const PIXEL_L1_RULES: string[] = [
    "dead-space-band", "edge-alignment-pixel", "margin-regularity", "saturation-band"
]

/** One labelled 0..1 score row (bars shared with the L0 axes view). */
@memo
function MetricRow(label: string, value: double): void {
    Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 6, contentAlignment: Alignment.StartCenter }) {
        Text(label, { fontSize: 11, color: COLOR_JSON_TEXT, width: 96 })
        Container({ width: BAR_MAX, height: 6, backgroundColor: COLOR_AESTH_TRACK, alignment: Alignment.StartCenter }) {
            if (value >= 0) Container({ width: (value * BAR_MAX.toDouble()).toInt(), height: 6, backgroundColor: scoreColor(value) })
        }
        Text(scoreLabel(value), { fontSize: 11, fontStyle: FontStyle.BOLD, color: scoreColor(value) })
    }
}

/** The Local tab: what the on-device judges (L1 pixels, L2 neural prior) found. */
@memo
function LocalJudgeTabView(
    judgementState: MutableState<JudgementReport | undefined>,
    scrollAdapter: ScrollAdapter
): void {
    Container({ sizePolicy: SizePolicy.Stretched, color: COLOR_JSON_BG }) {
        Scrollable(scrollAdapter, { orientation: Orientation.Vertical, sizePolicy: SizePolicy.Stretched, contentAlignment: Alignment.StartTop }) {
            const judgement = judgementState.value
            if (judgement !== undefined) {
                Column({
                    heightPolicy: SizePolicy.Wrapped,
                    contentAlignment: Alignment.StartTop,
                    padding: indents(8, 8),
                    contentGap: 3,
                }) {
                    Container({ heightPolicy: SizePolicy.Wrapped, padding: indents(4, 6) }) {
                        Text("Local · pixels — deterministic heuristics (no model)",
                            { fontSize: 11, fontStyle: FontStyle.BOLD, color: COLOR_JSON_TEXT })
                    }
                    MetricRow("coverage", judgement.coverage)
                    MetricRow("saturation", judgement.meanSaturation)
                    MetricRow("color", judgement.scoreFor(AestheticAxis.COLOR))
                    Container({ heightPolicy: SizePolicy.Wrapped, padding: indents(4, 6) }) {
                        Text(
                            "Local · neural — " + (judgement.neuralPrior >= 0
                                ? "ncnn aesthetic prior"
                                : "no local model (weights unavailable)"),
                            { fontSize: 11, fontStyle: FontStyle.BOLD, color: COLOR_JSON_TEXT })
                    }
                    MetricRow("neural prior", judgement.neuralPrior)
                    const l1Violations = pixelViolationsOf(judgement)
                    if (l1Violations.length > 0) {
                        Container({ heightPolicy: SizePolicy.Wrapped, padding: indents(4, 6) }) {
                            Text("Pixel findings", { fontSize: 11, fontStyle: FontStyle.BOLD, color: COLOR_JSON_TEXT })
                        }
                    }
                    RepeatByArray(l1Violations,
                        (v: AestheticViolation, i: int) => toCallsiteID("l1:" + i.toString() + ":" + v.rule + ":" + v.componentId),
                        (v: AestheticViolation, _i: int) => {
                            Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 6, contentAlignment: Alignment.StartTop, padding: indents(0, 2) }) {
                                Row({
                                    width: 40, height: 14,
                                    contentAlignment: Alignment.Center,
                                    backgroundColor: v.severity === AestheticSeverity.GATE ? COLOR_AESTH_BAD : COLOR_AESTH_OK,
                                }) {
                                    Text("pixel", { fontSize: 9, color: Color.White })
                                }
                                Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 1, contentAlignment: Alignment.StartTop }) {
                                    Text(v.rule + " · " + lastSegment(v.componentId), { fontSize: 10, fontStyle: FontStyle.BOLD, color: COLOR_JSON_TEXT })
                                    Text(v.directive, { fontSize: 10, color: COLOR_AESTH_HINT })
                                }
                            }
                        })
                    Text(layerStatusLine(judgement), { fontSize: 9, color: COLOR_AESTH_MUTED })
                }
            } else {
                Container({ sizePolicy: SizePolicy.Stretched, alignment: Alignment.StartTop, padding: indents(8, 8) }) {
                    Text("no local judgement yet", { fontSize: 12, color: COLOR_AESTH_MUTED })
                }
            }
        }
        ScrollBar(scrollAdapter, Orientation.Vertical, { displayMode: ScrollBarDisplayMode.On })
    }
}

/** Violations the raster layer owns (see PIXEL_L1_RULES for the attribution rule). */
function pixelViolationsOf(judgement: JudgementReport): AestheticViolation[] {
    const out: AestheticViolation[] = []
    for (let i = 0; i < judgement.violations.length; i++) {
        if (PIXEL_L1_RULES.indexOf(judgement.violations[i].rule) >= 0) out.push(judgement.violations[i])
    }
    return out
}

/** The L3 tab: judge verdict alone, or its status note while pending/absent. */
@memo
function JudgeTabView(
    judgementState: MutableState<JudgementReport | undefined>,
    judgeNoteState: MutableState<string>,
    judgeModelNoteState: MutableState<string>,
    scrollAdapter: ScrollAdapter
): void {
    Container({ sizePolicy: SizePolicy.Stretched, color: COLOR_JSON_BG }) {
        Scrollable(scrollAdapter, { orientation: Orientation.Vertical, sizePolicy: SizePolicy.Stretched, contentAlignment: Alignment.StartTop }) {
            const judgement = judgementState.value
            if (judgement !== undefined) {
                JudgeVerdictView(judgement, judgeModelNoteState.value)
            } else {
                Container({ sizePolicy: SizePolicy.Stretched, alignment: Alignment.StartTop, padding: indents(8, 8) }) {
                    Text(
                        judgeNoteState.value.length > 0 ? judgeNoteState.value : "no judgement yet",
                        { fontSize: 12, color: COLOR_AESTH_MUTED }
                    )
                }
            }
        }
        ScrollBar(scrollAdapter, Orientation.Vertical, { displayMode: ScrollBarDisplayMode.On })
    }
}

/**
 * The Apply/Restore toggle of one hint row. Offered only when the fix is
 * expressible as a valid a2ui change for this case (see hintApply.ets).
 */
@memo
function HintToggleButton(
    v: AestheticViolation,
    hintApplied: MutableState<Map<string, AestheticViolation>>,
    caseIndexState: MutableState<CaseComponentIndex | undefined>,
    onToggleHint: (v: AestheticViolation) => void
): void {
    if (caseIndexState.value !== undefined && isHintExpressible(v, caseIndexState.value!)) {
        if (hintApplied.value.has(hintKey(v))) {
            Row({
                width: 48, height: 14,
                contentAlignment: Alignment.Center,
                backgroundColor: COLOR_AESTH_MUTED,
                onClick: () => { onToggleHint(v) },
            }) {
                Text("Restore", { fontSize: 9, color: Color.White })
            }
        } else {
            Row({
                width: 48, height: 14,
                contentAlignment: Alignment.Center,
                backgroundColor: COLOR_AESTH_OK,
                onClick: () => { onToggleHint(v) },
            }) {
                Text("Apply", { fontSize: 9, color: Color.White })
            }
        }
    }
}

/** Report body — separate memo fn so `report` is a definite parameter inside lambdas. */
@memo
function AestheticsReportView(
    report: AestheticsReport,
    scrollAdapter: ScrollAdapter,
    hintApplied: MutableState<Map<string, AestheticViolation>>,
    caseIndexState: MutableState<CaseComponentIndex | undefined>,
    onToggleHint: (v: AestheticViolation) => void
): void {
    Container({ sizePolicy: SizePolicy.Stretched, color: COLOR_JSON_BG }) {
        Scrollable(scrollAdapter, { orientation: Orientation.Vertical, sizePolicy: SizePolicy.Stretched, contentAlignment: Alignment.StartTop }) {
            Column({
                heightPolicy: SizePolicy.Wrapped,
                contentAlignment: Alignment.StartTop,
                padding: indents(8, 8),
                contentGap: 3,
            }) {
                // Attribution: the geometry measures follow Ngo et al. (2001),
                // "Aesthetics measurements for screen design" — the lineage the
                // scorecard's L0 is built on.
                Text("Tree geometry · Ngo et al. 2001 computable aesthetics + theme-grid rules",
                    { fontSize: 9, color: COLOR_AESTH_MUTED })
                // Axis scores
                RepeatByArray(AXES_DISPLAY,
                    (axis: string, _i: int) => toCallsiteID("axis:" + axis),
                    (axis: string, _i: int) => {
                        const score = report.scores.get(axis)
                        const value: double = score === undefined ? -1 : score
                        Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 6, contentAlignment: Alignment.StartCenter }) {
                            Text(axis, { fontSize: 11, color: COLOR_JSON_TEXT, width: 76 })
                            Container({ width: BAR_MAX, height: 6, backgroundColor: COLOR_AESTH_TRACK, alignment: Alignment.StartCenter }) {
                                if (value >= 0) Container({ width: (value * BAR_MAX.toDouble()).toInt(), height: 6, backgroundColor: scoreColor(value) })
                            }
                            Text(scoreLabel(value), { fontSize: 11, fontStyle: FontStyle.BOLD, color: scoreColor(value) })
                        }
                    })
                // Violation hints (directive text is the LLM-actionable part)
                if (report.violations.length > 0) {
                    Container({ heightPolicy: SizePolicy.Wrapped, padding: indents(4, 6) }) {
                        Text("Hints", { fontSize: 11, fontStyle: FontStyle.BOLD, color: COLOR_JSON_TEXT })
                    }
                }
                RepeatByArray(report.violations,
                    (v: AestheticViolation, i: int) => toCallsiteID("v:" + i.toString() + ":" + v.componentId + ":" + v.rule),
                    (v: AestheticViolation, _i: int) => {
                        const gate = v.severity === AestheticSeverity.GATE
                        Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 6, contentAlignment: Alignment.StartTop, padding: indents(0, 2) }) {
                            Row({
                                width: 34, height: 14,
                                contentAlignment: Alignment.Center,
                                backgroundColor: gate ? COLOR_AESTH_BAD : COLOR_AESTH_OK,
                            }) {
                                Text(gate ? "GATE" : "warn", { fontSize: 9, color: Color.White })
                            }
                            Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 1, contentAlignment: Alignment.StartTop }) {
                                Text(v.rule + " · " + lastSegment(v.componentId), { fontSize: 10, fontStyle: FontStyle.BOLD, color: COLOR_JSON_TEXT })
                                Text(v.directive, { fontSize: 10, color: COLOR_AESTH_HINT })
                            }
                            HintToggleButton(v, hintApplied, caseIndexState, onToggleHint)
                        }
                    })
                // Hints whose fix is currently applied but which no longer show
                // up as violations (their fix worked in the composed state) —
                // kept listed so each can still be restored individually.
                const leftover = leftoverAppliedHints(report, hintApplied.value)
                if (leftover.length > 0) {
                    Container({ heightPolicy: SizePolicy.Wrapped, padding: indents(4, 6) }) {
                        Text("Applied", { fontSize: 11, fontStyle: FontStyle.BOLD, color: COLOR_AESTH_GOOD })
                    }
                }
                RepeatByArray(leftover,
                    (v: AestheticViolation, _i: int) => toCallsiteID("h:" + hintKey(v)),
                    (v: AestheticViolation, _i: int) => {
                        Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 6, contentAlignment: Alignment.StartTop, padding: indents(0, 2) }) {
                            Row({
                                width: 48, height: 14,
                                contentAlignment: Alignment.Center,
                                backgroundColor: COLOR_AESTH_GOOD,
                            }) {
                                Text("applied", { fontSize: 9, color: Color.White })
                            }
                            Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 1, contentAlignment: Alignment.StartTop }) {
                                Text(v.rule + " · " + lastSegment(v.componentId), { fontSize: 10, fontStyle: FontStyle.BOLD, color: COLOR_JSON_TEXT })
                                Text(v.directive, { fontSize: 10, color: COLOR_AESTH_HINT })
                            }
                            HintToggleButton(v, hintApplied, caseIndexState, onToggleHint)
                        }
                    })
            }
        }
        ScrollBar(scrollAdapter, Orientation.Vertical, { displayMode: ScrollBarDisplayMode.On })
    }
}

const AXES_L3_DISPLAY: AestheticAxis[] = [
    AestheticAxis.HIERARCHY, AestheticAxis.AFFORDANCE, AestheticAxis.FIT, AestheticAxis.COLOR
]

/** The cascade judgement: composite, judge rubric axes, findings, layer statuses. */
@memo
function JudgeVerdictView(judgement: JudgementReport, model: string): void {
    Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 3, contentAlignment: Alignment.StartTop }) {
        Container({ heightPolicy: SizePolicy.Wrapped, padding: indents(4, 6) }) {
            Text(
                "Judge · " + judgement.profile + (model.length > 0 ? " · " + model : " · no model configured"),
                { fontSize: 11, fontStyle: FontStyle.BOLD, color: COLOR_JSON_TEXT })
        }
        Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 6, contentAlignment: Alignment.StartCenter }) {
            Text("composite", { fontSize: 11, color: COLOR_JSON_TEXT, width: 76 })
            Container({ width: BAR_MAX, height: 6, backgroundColor: COLOR_AESTH_TRACK, alignment: Alignment.StartCenter }) {
                Container({ width: (judgement.composite * BAR_MAX.toDouble()).toInt(), height: 6, backgroundColor: scoreColor(judgement.composite) })
            }
            Text(scoreLabel(judgement.composite), { fontSize: 11, fontStyle: FontStyle.BOLD, color: scoreColor(judgement.composite) })
        }
        RepeatByArray(AXES_L3_DISPLAY,
            (axis: AestheticAxis, _i: int) => toCallsiteID("jaxis:" + axis.toString()),
            (axis: AestheticAxis, _i: int) => {
                const value = judgement.scoreFor(axis)
                Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 6, contentAlignment: Alignment.StartCenter }) {
                    Text(axisName(axis), { fontSize: 11, color: COLOR_JSON_TEXT, width: 76 })
                    Container({ width: BAR_MAX, height: 6, backgroundColor: COLOR_AESTH_TRACK, alignment: Alignment.StartCenter }) {
                        if (value >= 0) Container({ width: (value * BAR_MAX.toDouble()).toInt(), height: 6, backgroundColor: scoreColor(value) })
                    }
                    Text(scoreLabel(value), { fontSize: 11, fontStyle: FontStyle.BOLD, color: scoreColor(value) })
                }
            })
        RepeatByArray(judgement.judgeFindings,
            (f: JudgeFinding, i: int) => toCallsiteID("jf:" + i.toString() + ":" + f.id + ":" + f.rule),
            (f: JudgeFinding, _i: int) => {
                Row({ heightPolicy: SizePolicy.Wrapped, contentGap: 6, contentAlignment: Alignment.StartTop, padding: indents(0, 2) }) {
                    Row({
                        width: 48, height: 14,
                        contentAlignment: Alignment.Center,
                        backgroundColor: f.severity === AestheticSeverity.GATE ? COLOR_AESTH_BAD : COLOR_AESTH_OK,
                    }) {
                        Text("judge", { fontSize: 9, color: Color.White })
                    }
                    Column({ heightPolicy: SizePolicy.Wrapped, contentGap: 1, contentAlignment: Alignment.StartTop }) {
                        Text(axisName(f.axis) + " · " + (f.id.length > 0 ? f.id : "screen"), { fontSize: 10, fontStyle: FontStyle.BOLD, color: COLOR_JSON_TEXT })
                        Text(f.directive, { fontSize: 10, color: COLOR_AESTH_HINT })
                    }
                }
            })
        if (judgement.judgeSummary.length > 0) {
            Text(judgement.judgeSummary, { fontSize: 10, color: COLOR_AESTH_MUTED })
        }
        Text(layerStatusLine(judgement), { fontSize: 9, color: COLOR_AESTH_MUTED })
    }
}

/** Compact layer status footer, e.g. "l0 ran · l1 ran · l2 skipped: no weights · l3 ran". */
function layerStatusLine(judgement: JudgementReport): string {
    let out = ""
    for (const entry of judgement.layers) {
        if (out.length > 0) out += " · "
        out += entry[0] + " " + entry[1]
    }
    return out
}

/** Applied hints that the (re-assessed) report no longer lists as violations. */
function leftoverAppliedHints(report: AestheticsReport, applied: Map<string, AestheticViolation>): AestheticViolation[] {
    const present = new Set<string>()
    for (let i = 0; i < report.violations.length; i++) {
        present.add(hintKey(report.violations[i]))
    }
    const out: AestheticViolation[] = []
    for (const entry of applied.entries()) {
        if (!present.has(entry[0])) out.push(entry[1])
    }
    return out
}
const COLOR_DIVIDER: Color = Color.create(0xD5D8DC)       // thin separators
const COLOR_TOGGLE_ON: Color = Color.create(0x27AE60)     // green
const COLOR_TOGGLE_OFF: Color = Color.create(0x7F8C8D)    // gray

function messageIsDeleteSurface(m: string): boolean {
    return m.indexOf("\"deleteSurface\":") >= 0
}

function isHeadless(): boolean {
    return Process.current().getEnv("HEADLESS") === "1"
}

function deleteSurfaceMessage(surfaceId: string): string {
    const deleteSurface: jsonx.JsonElement = new jsonx.JsonElement()
    deleteSurface.setElement("surfaceId", jsonx.JsonElement.createString(surfaceId))
    const root: jsonx.JsonElement = new jsonx.JsonElement()
    root.setElement("version", jsonx.JsonElement.createString("v0.9"))
    root.setElement("deleteSurface", deleteSurface)
    return JSON.stringifyJsonElement(root)
}

function relativize(path: string, base: string): string {
    if (path.length > base.length && path.substring(0, base.length) === base) {
        let r = path.substring(base.length)
        if (r.length > 0 && r.charCodeAt(0) === 47) r = r.substring(1) // '/'
        return r
    }
    return path
}

function statusColor(status: string | undefined): Color {
    if (status === "OK") return Color.Green
    if (status === "CRASH") return Color.Red
    if (status === "PARSE_ERROR") return Color.Red
    if (status === "EMPTY") return Color.Orange
    return Color.Gray
}

function loadStatusReport(): void {
    try {
        const content = readFileSync(REPORT_PATH)
        const root = JSON.parseJsonElement(content)
        if (root.jsonType !== jsonx.JsonType.JsonArray) return
        for (const el of root.asArray()) {
            const p = el.tryGetElement("path")
            const s = el.tryGetElement("status")
            if (p !== undefined && s !== undefined &&
                p.jsonType === jsonx.JsonType.JsonString && s.jsonType === jsonx.JsonType.JsonString) {
                statusByRel.set(p.asString(), s.asString())
            }
        }
    } catch (_e) {
        // no report yet — every file shows as "not run" (gray)
    }
}

const MARK_JSON_START = "===CASE_JSON_START==="
const MARK_JSON_END = "===CASE_JSON_END==="

/** Extracts the JSON payload to display in the source panel: the slice between the
 *  CASE_JSON markers if present, otherwise the whole file (BOM stripped). */
function extractJsonPayload(path: string): string {
    let raw: string
    try {
        raw = readFileSync(path)
    } catch (_e) {
        return "(unable to read file)"
    }
    if (raw.length > 0 && raw.charCodeAt(0) === 65279) raw = raw.substring(1)
    const jStart = raw.indexOf(MARK_JSON_START)
    const jEnd = raw.indexOf(MARK_JSON_END)
    if (jStart >= 0 && jEnd > jStart) {
        return raw.substring(jStart + MARK_JSON_START.length, jEnd).trim()
    }
    return raw.trim()
}

// Monotonic counter so every selection gets a FRESH surfaceId. Reusing the case's
// own surfaceId (e.g. "demo") across selections caused interference: deleteSurface +
// createSurface of the same id let the Surface slot reuse stale state, so later
// examples showed fragments of earlier ones. A unique id per selection guarantees a
// clean surface (fresh SurfaceState, fresh registry/catalog) every time.
class EpochCounter {
    private value: int = 0
    next(): int {
        const v = this.value
        this.value = this.value + 1
        return v
    }
}
const epochCounter: EpochCounter = new EpochCounter()

/** Remap every `"surfaceId":"<orig>"` occurrence in a message string per idMap.
    Handles various whitespace patterns around the colon (no space, single space, multiple spaces, tabs). */
function remapSurfaceIdsInMessage(m: string, idMap: Map<string, string>): string {
    let out = m
    for (const entry of idMap.entries()) {
        const orig = entry[0]
        const fresh = entry[1]
        // Handle common whitespace patterns: "surfaceId":<ws>"<orig>"
        // Try multiple patterns since ArkTS doesn't support RegExp
        const patterns = [
            `"surfaceId": "${orig}"`,      // single space
            `"surfaceId":"${orig}"`,       // no space
            `"surfaceId":  "${orig}"`,     // double space
            `"surfaceId": "${orig}"`,      // tab after colon
            `"surfaceId"\t:"${orig}"`,     // tab before colon (unlikely but handle it)
        ]
        for (const p of patterns) {
            out = out.split(p).join(`"surfaceId":"${fresh}"`)
        }
    }
    return out
}

function selectIndex(
    i: int,
    source: StreamSource,
    currentJsonSource: MutableState<string> | undefined,
    skipDeleteState: MutableState<boolean> | undefined,
    onCaseLoaded?: () => void,
    caseIndexState?: MutableState<CaseComponentIndex | undefined>
): void {
    const f = caseFiles[i]
    const loaded = loadCase(f)
    if (!loaded.ok) {
        console.log("[A2UI-BROWSER] load error " + relativize(f, caseBase) + ": " + loaded.error)
        return
    }
    if (caseIndexState !== undefined) {
        caseIndexState.value = buildCaseComponentIndex(loaded.messages)
    }
    replayCaseMessages(
        loaded, extractJsonPayload(f), [], source,
        currentJsonSource, skipDeleteState, onCaseLoaded)
}

/**
 * Push a loaded case into the stream: tear down previous surfaces, remap the
 * case's surfaceIds to fresh unique ones and replay its messages. Used both
 * for plain selection (`fixes` empty, `panelJson` = file payload) and for
 * hint application (`fixes` non-empty, `panelJson` = transformed stream) —
 * both replay from the same on-disk case, so toggling hints is always
 * recomputed from the original and stays interposable.
 */
function replayCaseMessages(
    loaded: CaseLoadResult,
    panelJson: string,
    fixes: AestheticViolation[],
    source: StreamSource,
    currentJsonSource: MutableState<string> | undefined,
    skipDeleteState: MutableState<boolean> | undefined,
    onCaseLoaded?: () => void
): void {
    // Clear all surface states from the SurfaceManager to prevent state leakage
    // between different test cases.
    source.manager?.cleanup()
    // Refresh the JSON source panel: the file payload, or the hint-fixed stream.
    if (currentJsonSource !== undefined) {
        currentJsonSource.value = panelJson
    }
    // Completely remove the previously active surfaces (unique ids) by pushing
    // deleteSurface messages. No need to reset the shared reader — the deleteSurface
    // cleans up the old surfaces and the new file's messages are processed sequentially.
    for (const id of currentSurfaceIds) source.reader.push(deleteSurfaceMessage(id))
    currentSurfaceIds = []
    if (!loaded.ok) return
    // Assign a fresh unique surfaceId per original id for this selection.
    const currentEpoch = epochCounter.next()
    const idMap = new Map<string, string>()
    const multi = loaded.surfaceIds.length > 1
    for (let j = 0; j < loaded.surfaceIds.length; j++) {
        const fresh = "case" + currentEpoch.toString() + (multi ? "_" + j.toString() : "")
        idMap.set(loaded.surfaceIds[j], fresh)
        currentSurfaceIds.push(fresh)
    }
    // Replay the test case with remapped surfaceIds; in skip-delete mode, filter out
    // the case's own deleteSurface so the freshly-created surface stays visible.
    const skip = skipDeleteState === undefined ? true : skipDeleteState.value
    for (let k = 0; k < loaded.messages.length; k++) {
        let m = loaded.messages[k]
        if (skip && messageIsDeleteSurface(m)) continue
        if (fixes.length > 0) m = applyHintFixesToMessage(m, fixes)
        m = remapSurfaceIdsInMessage(m, idMap)
        source.reader.push(m)
    }
    if (onCaseLoaded !== undefined) onCaseLoaded()
}

@memo
function BrowserApp(app: ApplicationContext): void {
    const selected = rememberMutableState<int>(0)
    // autoScrollToEnd=false: a file list starts at the top (first item selected), unlike
    // a chat log — true would scroll to the bottom on startup and mismatch the selection.
    const fileListAdapter = rememberScrollAdapter(0, false)
    const previewAdapter = rememberScrollAdapter(0, false)
    const settingsStorage = Settings()
    // Skip-deleteSurface moved to the settings page; persisted with the rest.
    const skipDeleteState = settingsSkipDeleteSurfaceState(settingsStorage)
    const currentJsonSource = rememberMutableState<string>(
        caseFiles.length > 0 ? extractJsonPayload(caseFiles[0]) : ""
    )
    const searchQuery = rememberMutableState<string>("")
    const searchActive = rememberMutableState<boolean>(false)
    const searchMatchIdx = rememberMutableState<int>(0)
    const jsonScrollAdapter = rememberScrollAdapter(0, false)
    const jsonPanelFocus = rememberFocusState()
    const browserSource = rememberDisposable<StreamSource>(
        () => new StreamSource(new BlockingChunkReader()),
        (s?: StreamSource) => { s?.reader.signalEof() })
    // Aesthetics pane state: report of the currently selected case + epoch guard
    // for stale settle callbacks. jsonHeightState splits the JSON column
    // vertically: source on top, aesthetics hints below.
    const aestheticsReport = rememberMutableState<AestheticsReport | undefined>(undefined)
    const aestheticsNote = rememberMutableState<string>("")
    // LLM-driven judgement: the full cascade (L0+L1+L3 vision judge) on the
    // settled case, published beside the L0 report the hint list drives from.
    const judgementState = rememberMutableState<JudgementReport | undefined>(undefined)
    const judgeNoteState = rememberMutableState<string>("")
    const assessEpoch = rememberMutableState<int>(0)
    const aesthScrollAdapter = rememberScrollAdapter(0, false)
    const judgeScrollAdapter = rememberScrollAdapter(0, false)
    const jsonHeightState = rememberMutableState<int>(300)
    // Hint application: the applied violations keyed by hintKey. Always
    // recomputed from the ORIGINAL case messages with all applied fixes
    // folded in insertion order — fixes superpose and any one is removable.
    const hintApplied = rememberMutableState<Map<string, AestheticViolation>>(new Map<string, AestheticViolation>())
    const caseIndexState = rememberMutableState<CaseComponentIndex | undefined>(undefined)
    // Settings page (aesthetics judge model/key/profile) replaces the browser body.
    const settingsOpenState = rememberMutableState<boolean>(false)
    const settingsScrollAdapter = rememberScrollAdapter(0, false)
    const judgeApiKeyState = settingsApiKeyState(settingsStorage)
    // Which L3 model produced the current judgement (shown on the Remote tab).
    const judgeModelNoteState = rememberMutableState<string>("")
    // The app context owns the shared HTTP client; judge assessments borrow it
    // and never construct or dispose one of their own.
    const judgeHttpClient = app.getHttpClient()
    const control = app.getApplicationControl()
    const dispatcher = app.getDispatcher()
    const onCaseLoaded = (): void => {
        const rel = relativize(caseFiles[selected.value], caseBase)
        scheduleAestheticsAssessment(control, dispatcher, browserSource, assessEpoch, aestheticsReport, aestheticsNote, judgementState, judgeNoteState, judgeModelNoteState, caseIndexState, judgeHttpClient, settingsStorage, rel)
    }
    const clearAppliedHints = (): void => {
        hintApplied.value = new Map<string, AestheticViolation>()
    }
    // Leaving settings re-selects the case: edits (skip-deleteSurface, model,
    // key, profile) affect both the replay and the judgement, and selectIndex
    // replays and re-assesses in one pass.
    const closeSettings = (): void => {
        settingsOpenState.value = false
        if (caseFiles.length === 0) return
        clearAppliedHints()
        selectIndex(selected.value, browserSource, currentJsonSource, skipDeleteState, onCaseLoaded, caseIndexState)
    }
    const toggleHint = (v: AestheticViolation): void => {
        const key = hintKey(v)
        const next = new Map<string, AestheticViolation>()
        for (const entry of hintApplied.value.entries()) next.set(entry[0], entry[1])
        if (!next.delete(key) && v.fix !== undefined) next.set(key, v)
        hintApplied.value = next
        const f = caseFiles[selected.value]
        const loaded = loadCase(f)
        if (!loaded.ok) return
        const fixes: AestheticViolation[] = []
        for (const entry of next.entries()) fixes.push(entry[1])
        const transformed = transformCaseMessages(loaded.messages, fixes)
        replayCaseMessages(
            loaded, transformed.join("\n"), fixes, browserSource,
            currentJsonSource, skipDeleteState, onCaseLoaded)
    }
    // Split-pane widths: file list (left), JSON source (middle), preview fills the rest.
    const listWidthState = rememberMutableState<int>(260)
    const jsonWidthState = rememberMutableState<int>(320)
    const MIN_LIST: int = 120
    const MIN_JSON: int = 120
    const MIN_JSON_H: int = 100
    withTheme(A2uiBrowserTheme) {
        // ZStack, not a swap: the settings page must NOT unmount the browser body —
        // unmounting tears down the streaming host and the preview never comes back.
        ZStack({ alignment: Alignment.StartTop, sizePolicy: SizePolicy.Stretched }) {
        Column({ contentAlignment: Alignment.StartTop, backgroundColor: COLOR_PREVIEW_BG }) {
            // Trigger initial selection on first mount
            OnAppear(() => {
                if (caseFiles.length > 0) {
                    clearAppliedHints()
                    selectIndex(0, browserSource, currentJsonSource, skipDeleteState, onCaseLoaded, caseIndexState)
                }
            })
            // Header bar — content height only, so it doesn't eat half the window.
            Row({
                contentAlignment: Alignment.StartCenter,
                contentGap: 16,
                heightPolicy: SizePolicy.Wrapped,
                backgroundColor: COLOR_HEADER,
            }) {
                Text("A2UI Browser", { fontSize: 16, fontStyle: FontStyle.BOLD, color: Color.White })
                Text(caseFiles.length.toString() + " files", { fontSize: 12, color: COLOR_HEADER_SUB })
                // Judge status + entry to the settings page. Without a key the
                // cascade reports L3 as skipped; the page is where one is added.
                // The key is read inside the content lambda so the label updates
                // when the page commits a new one.
                Button({
                    backgroundColor: judgeApiKeyState.value.length > 0 ? COLOR_TOGGLE_ON : COLOR_TOGGLE_OFF,
                    onClick: () => { settingsOpenState.value = !settingsOpenState.value },
                }, () => {
                    Text(
                        "Settings · judge " + (judgeApiKeyState.value.length > 0 ? "on" : "off"),
                        { fontSize: 11, color: Color.White }
                    )
                })
            }
            // Body — fills the remaining height. Three panels separated by draggable
            // dividers: file list | JSON source | preview (fills rest).
            Row({
                contentAlignment: Alignment.StartTop,
                heightPolicy: SizePolicy.Stretched,
            }) {
                // File list panel — width controlled by drag divider.
                Column({
                    width: listWidthState.value,
                    heightPolicy: SizePolicy.Stretched,
                    backgroundColor: Color.White,
                }) {
                    Container({ sizePolicy: SizePolicy.Stretched }) {
                        Scrollable(fileListAdapter, {
                            orientation: Orientation.Vertical,
                            backgroundColor: Color.White,
                        }) {
                            RepeatByArray(caseFiles,
                                (f: string, _i: int) => toCallsiteID(f),
                                (f: string, i: int) => {
                                    const rel = relativize(f, caseBase)
                                    const st = statusByRel.get(rel)
                                    Row({
                                        widthPolicy: SizePolicy.Stretched,
                                        height: 30,
                                        contentAlignment: Alignment.StartCenter,
                                        backgroundColor: selected.value === i
                                            ? COLOR_SELECTED
                                            : (i % 2 === 0 ? COLOR_ROW_ODD : COLOR_ROW_EVEN),
                                        onClick: () => {
                                            selected.value = i
                                            clearAppliedHints()
                                            selectIndex(i, browserSource, currentJsonSource, skipDeleteState, onCaseLoaded, caseIndexState)
                                        },
                                    }) {
                                        const tag = st !== undefined ? "[" + st + "] " : ""
                                        Text(tag + rel, {
                                            fontSize: 13,
                                            oneline: true,
                                            color: selected.value === i ? COLOR_SELECTED_TEXT : statusColor(st),
                                        })
                                    }
                                })
                        }
                        ScrollBar(fileListAdapter, Orientation.Vertical, {
                            displayMode: ScrollBarDisplayMode.On,
                        })
                    }
                }
                    // Divider — draggable: resize file list panel.
                    DraggableDivider(listWidthState, MIN_LIST)
                    // JSON source panel.
                    Column({
                        width: jsonWidthState.value,
                        heightPolicy: SizePolicy.Stretched,
                        backgroundColor: COLOR_JSON_BG,
                        contentAlignment: Alignment.StartTop,
                        onKeyDown: (event: KeyboardEvent) => {
                            // Ctrl+F toggles search
                            if (event.key === Key.F && event.modifiers.has(KeyboardModifiers.Control)) {
                                searchActive.value = !searchActive.value
                                if (!searchActive.value) { searchQuery.value = "" }
                                else { scheduleCallback(() => { jsonPanelFocus.focus() }) }
                                return
                            }
                            if (!searchActive.value) return
                            if (event.key === Key.Escape) {
                                searchQuery.value = ""
                                searchActive.value = false
                            } else if (event.key === Key.Backspace) {
                                const q = searchQuery.value
                                if (q.length > 0) {
                                    searchQuery.value = q.substring(0, q.length - 1)
                                    searchMatchIdx.value = 0
                                    scrollToCurrentMatch(currentJsonSource.value, searchQuery.value, 0, jsonScrollAdapter)
                                }
                            } else if (event.key === Key.Enter) {
                                searchActive.value = false
                            } else {
                                const ch = (() => {
                                    if (event.key === Key.A) return "A"; if (event.key === Key.B) return "B"
                                    if (event.key === Key.C) return "C"; if (event.key === Key.D) return "D"
                                    if (event.key === Key.E) return "E"; if (event.key === Key.F) return "F"
                                    if (event.key === Key.G) return "G"; if (event.key === Key.H) return "H"
                                    if (event.key === Key.I) return "I"; if (event.key === Key.J) return "J"
                                    if (event.key === Key.K) return "K"; if (event.key === Key.L) return "L"
                                    if (event.key === Key.M) return "M"; if (event.key === Key.N) return "N"
                                    if (event.key === Key.O) return "O"; if (event.key === Key.P) return "P"
                                    if (event.key === Key.Q) return "Q"; if (event.key === Key.R) return "R"
                                    if (event.key === Key.S) return "S"; if (event.key === Key.T) return "T"
                                    if (event.key === Key.U) return "U"; if (event.key === Key.V) return "V"
                                    if (event.key === Key.W) return "W"; if (event.key === Key.X) return "X"
                                    if (event.key === Key.Y) return "Y"; if (event.key === Key.Z) return "Z"
                                    if (event.key === Key.Number0) return "0"; if (event.key === Key.Number1) return "1"
                                    if (event.key === Key.Number2) return "2"; if (event.key === Key.Number3) return "3"
                                    if (event.key === Key.Number4) return "4"; if (event.key === Key.Number5) return "5"
                                    if (event.key === Key.Number6) return "6"; if (event.key === Key.Number7) return "7"
                                    if (event.key === Key.Number8) return "8"; if (event.key === Key.Number9) return "9"
                                    if (event.key === Key.Space) return " "
                                    if (event.key === Key.Period) return "."; if (event.key === Key.Minus) return "-"
                                    if (event.key === Key.Slash) return "/"
                                    return ""
                                })()
                                if (ch.length > 0) {
                                    searchQuery.value = searchQuery.value + ch
                                    searchMatchIdx.value = 0
                                    scrollToCurrentMatch(currentJsonSource.value, searchQuery.value, 0, jsonScrollAdapter)
                                }
                            }
                        },
                    }) {
                        UseStyle({ focusable: true })
                        focusBy(jsonPanelFocus)
                        OnAppear(() => {
                            if (searchActive.value) jsonPanelFocus.focus()
                        })
                        // Top half: JSON source, height controlled by the divider below.
                        Column({
                            height: jsonHeightState.value,
                        }) {
                        Row({
                            contentAlignment: Alignment.StartCenter,
                            contentGap: 6,
                            heightPolicy: SizePolicy.Wrapped,
                            backgroundColor: COLOR_HEADER,
                        }) {
                            Text("JSON Source", { fontSize: 11, fontStyle: FontStyle.BOLD, color: Color.White })
                            // Search bar
                            Row({
                                width: 140, height: 18,
                                contentAlignment: Alignment.StartCenter,
                                backgroundColor: COLOR_HEADER_SUB,
                                onClick: () => {
                                    searchActive.value = !searchActive.value
                                    if (!searchActive.value) { searchQuery.value = ""; searchMatchIdx.value = 0 }
                                },
                            }) {
                                const q = searchQuery.value
                                const total = memoize(() => countMatches(currentJsonSource.value, searchQuery.value))
                                const cur = q.length > 0 ? (searchMatchIdx.value + 1).toString() + "/" + total.toString() : ""
                                Text(searchActive.value
                                    ? "🔍 " + q + "  " + cur
                                    : "🔍 Find", { fontSize: 10, color: Color.White })
                            }
                            // Prev match
                            if (searchActive.value) Row({
                                width: 18, height: 18, backgroundColor: COLOR_HEADER_SUB,
                                onClick: () => {
                                    const total = countMatches(currentJsonSource.value, searchQuery.value)
                                    if (total > 0) {
                                        let idx = searchMatchIdx.value - 1
                                        if (idx < 0) idx = total - 1
                                        searchMatchIdx.value = idx
                                        scrollToCurrentMatch(currentJsonSource.value, searchQuery.value, idx, jsonScrollAdapter)
                                    }
                                },
                            }) { Text("◀", { fontSize: 10, color: Color.White }) }
                            // Next match
                            if (searchActive.value) Row({
                                width: 18, height: 18, backgroundColor: COLOR_HEADER_SUB,
                                onClick: () => {
                                    const total = countMatches(currentJsonSource.value, searchQuery.value)
                                    if (total > 0) {
                                        let idx = searchMatchIdx.value + 1
                                        if (idx >= total) idx = 0
                                        searchMatchIdx.value = idx
                                        scrollToCurrentMatch(currentJsonSource.value, searchQuery.value, idx, jsonScrollAdapter)
                                    }
                                },
                            }) { Text("▶", { fontSize: 10, color: Color.White }) }
                            // Copy button
                            Row({
                                width: 60, height: 18,
                                onClick: () => {
                                    const src = currentJsonSource.value
                                    if (src.length > 0) app.copyToClipboard(src)
                                },
                            }) {
                                Text("📋 Copy", { fontSize: 10, color: Color.White })
                            }
                        }
                        Container({ color: COLOR_JSON_BG, sizePolicy: SizePolicy.Stretched }) {
                            if (currentJsonSource.value.length === 0) {
                                Text("(no file selected)", { fontSize: 13, color: COLOR_JSON_TEXT, widthPolicy: SizePolicy.Stretched })
                            } else {
                                Container({ sizePolicy: SizePolicy.Stretched }) {
                                    // clippable: without it the line column paints past the
                                    // fixed-height viewport into the aesthetics pane below.
                                    Scrollable(jsonScrollAdapter, { orientation: Orientation.Vertical, sizePolicy: SizePolicy.Stretched, contentAlignment: Alignment.StartTop, clippable: true }) {
                                        RepeatByArray(memoize(() => currentJsonSource.value.split("\n")),
                                            (line: string, lineIdx: int) => toCallsiteID(lineIdx.toString() + ":" + line),
                                            (line: string, lineIdx: int) => {
                                                Container({
                                                    backgroundColor: searchQuery.value.length > 0 && line.indexOf(searchQuery.value) >= 0 ? COLOR_MATCH : undefined,
                                                    alignment: Alignment.StartTop,
                                                    widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped
                                                }) {
                                                    Text(line, { fontSize: 13, color: COLOR_JSON_TEXT, widthPolicy: SizePolicy.Stretched, alignment: Alignment.StartTop })
                                                }
                                            })
                                    }
                                    ScrollBar(jsonScrollAdapter, Orientation.Vertical, { displayMode: ScrollBarDisplayMode.On })
                                }
                            }
                        }
                        } // top half (JSON source)
                        // Divider — draggable vertically: resize JSON source vs aesthetics panes.
                        DraggableHDivider(jsonHeightState, MIN_JSON_H)
                        // Bottom half: aesthetics scores + directive hints for the rendered case.
                        AestheticsPanel(
                            aestheticsReport, aestheticsNote, aesthScrollAdapter,
                            hintApplied, caseIndexState, toggleHint,
                            judgementState, judgeNoteState, judgeModelNoteState, judgeScrollAdapter, onCaseLoaded)
                    }
                    // Divider — draggable: resize JSON source panel.
                    DraggableDivider(jsonWidthState, MIN_JSON)
                    // Preview area — Scrollable + ScrollBar so tall rendered surfaces
                    // (e.g. dashboard) can be inspected without clipping.
                    Container({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        backgroundColor: COLOR_PREVIEW_BG,
                    }) {
                        // White canvas behind the case: the sweep's headless window
                        // is white, and text-contrast resolution walks up to this
                        // backdrop — a tinted one would score the same case
                        // differently from the sweep baseline.
                        Scrollable(previewAdapter, {
                            orientation: Orientation.Vertical,
                            backgroundColor: Color.White,
                            padding: indents(4, 8),
                        }) {
                            A2uiStreamHost(app, browserSource)
                        }
                        ScrollBar(previewAdapter, Orientation.Vertical, {
                            displayMode: ScrollBarDisplayMode.On,
                        })
                    }
                }
            }
            // Settings page overlays the body (body stays mounted underneath).
            if (settingsOpenState.value) {
                AestheticsSettingsPage(settingsScrollAdapter, closeSettings)
            }
        }
    }
}

const COLOR_MATCH: Color = Color.create(0xFFD54F)       // amber highlight for all matches
const COLOR_MATCH_CUR: Color = Color.create(0xFF9800)   // deeper amber for current match


function countMatches(text: string, query: string): int {
    if (query.length === 0 || text.length === 0) return 0
    let count = 0; let pos = 0
    while (true) { pos = text.indexOf(query, pos); if (pos < 0) break; count++; pos++ }
    return count
}

function scrollToCurrentMatch(text: string, query: string, matchIdx: int, adapter: ScrollAdapter): void {
    const lines = matchLineNumbers(text, query)
    if (matchIdx >= lines.length) return
    const allLines = text.split("\n")
    const targetLine = lines[matchIdx]
    const ratio = targetLine.toFloat() / allLines.length.toFloat()
    const offset = ratio * adapter.scrollAmount
    if (offset > 0) adapter.scrollTo(offset, 100)
}

function matchLineNumbers(text: string, query: string): int[] {
    const out: int[] = []
    if (query.length === 0) return out
    let pos = text.indexOf(query, 0)
    if (pos < 0) return out
    let line = 0; let charIdx = 0
    while (charIdx < text.length && pos >= 0) {
        while (charIdx < pos && charIdx < text.length) {
            if (text.charCodeAt(charIdx) === 10) line++
            charIdx++
        }
        out.push(line)
        pos = text.indexOf(query, pos + 1)
    }
    return out
}

// ---- Mobile Samples Browser ----------------------------------------------------

/** Material Design chevron-left path (24×24 viewBox). */
const CHEVRON_LEFT_SVG: string = "M15.41 7.41L14 6l-6 6 6 6 1.41-1.41L10.83 12z"
/** Material Design chevron-right path (24×24 viewBox). */
const CHEVRON_RIGHT_SVG: string = "M10 6L8.59 7.41 13.17 12l-4.58 4.59L10 18l6-6z"

// Minimum touch-target size per Android Material Design guidelines.
const MIN_TOUCH_SIZE: int = 48
// Top safe-area spacer to avoid camera cutouts / status-bar overlap.
// 48 px covers most device notches + status-bar height combined.
const SAFE_TOP: int = 48

@memo
function MobileBrowserApp(app: ApplicationContext): void {
    const selected = rememberMutableState<int>(0)
    const browserSource = rememberDisposable<StreamSource>(
        () => new StreamSource(new BlockingChunkReader()),
        (s?: StreamSource) => { s?.reader.signalEof() })

    withTheme(A2uiBrowserTheme) {
        Column({
            contentAlignment: Alignment.StartTop,
            backgroundColor: COLOR_PREVIEW_BG,
            heightPolicy: SizePolicy.Stretched,
        }) {
            OnAppear(() => {
                if (caseFiles.length > 0) selectIndex(0, browserSource, undefined, undefined)
            })
            // Android-only top safe-area spacer — keeps content clear of camera
            // punch-hole / notch. OHOS provides system-level avoid areas.
            if (Platform.os == OS.Android) {
                Container({ height: SAFE_TOP, backgroundColor: COLOR_HEADER })
            }
            // Navigation bar — taller for comfortable touch targets.
            Row({
                contentAlignment: Alignment.Center,
                height: 56,
                widthPolicy: SizePolicy.Stretched,
                backgroundColor: COLOR_HEADER,
                contentGap: 12,
            }) {
                // Back button — 48×48 touch target per Android MD guidelines.
                Row({
                    width: MIN_TOUCH_SIZE, height: MIN_TOUCH_SIZE,
                    contentAlignment: Alignment.Center,
                    backgroundColor: selected.value > 0 ? COLOR_TOGGLE_ON : COLOR_TOGGLE_OFF,
                    onClick: () => {
                        if (selected.value > 0) {
                            selected.value = selected.value - 1
                            selectIndex(selected.value, browserSource, undefined, undefined)
                        }
                    },
                }) {
                    IconByPathSVG(24, CHEVRON_LEFT_SVG, { foreground: Color.White })
                }
                // Page title + indicator
                Column({
                    widthPolicy: SizePolicy.Stretched,
                    contentAlignment: Alignment.Center,
                }) {
                    Text(SAMPLES_PAGES[selected.value].title, {
                        fontSize: 18,
                        fontStyle: FontStyle.BOLD,
                        color: Color.White,
                        oneline: true,
                    })
                    Text(
                        (selected.value + 1).toString() + " / " + SAMPLES_PAGES.length.toString(),
                        { fontSize: 12, color: COLOR_HEADER_SUB }
                    )
                }
                // Forward button — 48×48 touch target.
                Row({
                    width: MIN_TOUCH_SIZE, height: MIN_TOUCH_SIZE,
                    contentAlignment: Alignment.Center,
                    backgroundColor: selected.value < SAMPLES_PAGES.length - 1 ? COLOR_TOGGLE_ON : COLOR_TOGGLE_OFF,
                    onClick: () => {
                        if (selected.value < SAMPLES_PAGES.length - 1) {
                            selected.value = selected.value + 1
                            selectIndex(selected.value, browserSource, undefined, undefined)
                        }
                    },
                }) {
                    IconByPathSVG(24, CHEVRON_RIGHT_SVG, { foreground: Color.White })
                }
            }
            // Preview fills the rest of the window.
            Container({ sizePolicy: SizePolicy.Stretched }) {
                A2uiStreamHost(app, browserSource)
            }
        }
    }
}

// ---- Entry point -------------------------------------------------------------

// Module scope so every entry path registers it. Registration only stores a
// factory — the generated peer loads the .so lazily, at first class use — so an
// unused backend costs nothing.
registerGav1Backend()

export function main(): void {
    Libc.initCrashHandlers()

    // Wire the Ticker timer scheduler — without it Ticker components are no-ops
    // (games like Blocks/Dino never auto-advance). Same pattern as the
    // a2ui-server renderer app.
    const installTickerScheduler = (appCtx: ApplicationContext): void => {
        const d = appCtx.getDispatcher()
        // @SuppressWarnings("constant-condition")
        if (d != undefined) {
            const scheduler: TickerScheduler = {
                // @SuppressWarnings("redundant-non-null-assertion")
                setInterval: (cb: () => void, intervalMs: int): int => d!.setInterval(cb, intervalMs),
                // @SuppressWarnings("redundant-non-null-assertion")
                clearInterval: (id: int): void => d!.clearInterval(id),
            }
            SurfaceState.scheduler = scheduler
        }
    }

    if (isMobileMode()) {
        initMobileFiles()
        RunApplication(MobileBrowserApp, {
            appTitle: "A2UI Samples",
            enableDebug: true,
            frameWidth: 400,
            frameHeight: 800,
            headless: isHeadless(),
            graspUrl: getGraspProxyEnv() ?? "a2ui-browser@localhost:4001",
            onInitApp: (app) => installTickerScheduler(app),
            onDeinitApp: () => {
                Libc.exit(0)
            },
        })
        return
    }

    const envDir = Process.current().getEnv("A2UI_CASES_DIR")
    caseBase = envDir.length > 0 ? envDir : DEFAULT_DIR
    if (caseBase.length > 0 && caseBase.charCodeAt(caseBase.length - 1) === 47) {
        caseBase = caseBase.substring(0, caseBase.length - 1)
    }
    caseFiles = walkJsonFiles(caseBase)
    loadStatusReport()
    RunApplication(BrowserApp, {
        appTitle: "A2UI Browser",
        enableDebug: true,
        frameWidth: 1000,
        frameHeight: 720,
        headless: isHeadless(),
        graspUrl: getGraspProxyEnv() ?? "a2ui-browser@localhost:4001",
        onInitApp: (app) => installTickerScheduler(app),
        onDeinitApp: () => {
            Libc.exit(0)
        },
    })
}

// ---- Mobile entry point (AppEntryLauncher → platform native surface) --------

function initMobileFiles(): void {
    if (Platform.isMobile()) {
        const candidates: string[] = []
        if (Platform.os == OS.Android) {
            // Android: native AssetLoader copies files from assets/res/ to
            // the app's internal data directory.  The exact path depends on
            // the package name declared in AndroidManifest.xml.
            candidates.push("/data/data/com.arkui3.a2uibrowser/files")
            // Generic fallback via env var (set on some devices/emulators)
            const androidData = Process.current().getEnv("ANDROID_DATA")
            if (androidData.length > 0) {
                candidates.push(androidData + "/data/com.huawei.arkui3.a2uibrowser/files")
            }
        } else if (Platform.os == OS.IOS) {
            const iosResDir = Process.current().getEnv("A2UI_RES_DIR")
            if (iosResDir.length > 0) {
                candidates.push(iosResDir)
            }
        } else {
            // OHOS rawfile paths — try the modern /data/app/el2 sandbox first,
            // then fall back to the legacy /data/storage path.
            // Use a glob-like search: /data/app/el2/<userId>/base/<bundle>/haps/entry/files
            const ohosBundle = "com.huawei.arkui3.a2uibrowser"
            const userIds = ["100", "0"]
            for (const uid of userIds) {
                candidates.push("/data/app/el2/" + uid + "/base/" + ohosBundle + "/haps/entry/files")
            }
            candidates.push("/data/storage/el2/base/files")
            candidates.push("/data/storage/el2/base/haps/entry/files")
        }
        let found = false
        for (const dir of candidates) {
            try {
                readFileSync(dir + "/" + SAMPLES_PAGES[0].file)
                caseBase = dir
                found = true
                break
            } catch (_e) {
                // try next candidate
            }
        }
        if (!found) {
            caseBase = candidates[0]  // fallback
        }
    } else {
        caseBase = SAMPLES_DIR
    }
    caseFiles = SAMPLES_PAGES.map<string>((p: SamplePage) => caseBase + "/" + p.file)
}

export class BrowserEntry extends AppEntryLauncher {
    static start(width: long, height: long, userData: string): void {
        if (Platform.os != OS.Android) {
            Libc.initCrashHandlers()
        }
        initMobileFiles()
        AppEntryLauncher.start(new BrowserUserView(width, height), userData)
    }
}

class BrowserUserView extends UserView {
    private w: long
    private h: long

    constructor(width: long, height: long) {
        super()
        this.w = width
        this.h = height
    }

    getApp(): ApplicationEntry {
        return applicationEntry(MobileBrowserApp)
    }

    getOptions(): ApplicationOptions {
        return {
            appTitle: "A2UI Samples",
            enableDebug: true,
            frameWidth: this.w.toInt(),
            frameHeight: this.h.toInt(),
            headless: false,
            graspUrl: getGraspProxyEnv(),
            onDeinitApp: () => {
                Libc.exit(0)
            },
        }
    }
}
