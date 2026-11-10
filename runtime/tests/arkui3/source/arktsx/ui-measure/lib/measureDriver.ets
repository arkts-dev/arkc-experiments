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

/**
 * One case, one process: render the a2ui case file headlessly under the
 * profile's theme, wait for the settled frame, capture the evidence (PNG +
 * hierarchy dump), and judge it through the aesthetics cascade. Prints one
 * `[UI-MEASURE] <json>` machine line — every render outcome (OK, CRASH,
 * EMPTY, PARSE_ERROR) is baseline data, so all of them exit 0; only the
 * failure to produce a verdict at all exits 1.
 *
 * Deliberately NOT installed: TickerScheduler (the browser GUI's game ticker)
 * — an animating case would burn the whole settle budget and capture a
 * nondeterministic frame. Cases settle on their first static frame, matching
 * the sweep driver.
 */

import { Libc } from "arktsx.libc"
import { DirectBuffer, Dispatcher, Process, ensureDirSync, readFileBinarySync, readFileSync, writeBufferToFile, writeFileSync } from "arktsx.io"
import {
    A2UIThemeDark,
    A2UIThemeLight,
    A2uiStreamHost,
    BlockingChunkReader,
    StreamSource,
    freshQuiesceState,
    loadCase,
    waitQuiescentThen,
} from "arktsx.a2ui"
import {
    AestheticsCascade,
    CascadeConfig,
    CascadeInput,
    collectCaseScope,
    cropPixelFrame,
    jpegBase64OfFrame,
    MeasuredBox,
    pixelFrameFromPng,
    PixelFrame,
    visionJudgeConfigFromEnv,
    visionJudgeConfigFromValues,
} from "arktsx.aesthetics"
import {
    ApplicationContext,
    ApplicationControl,
    RunApplication,
    ComponentHierarchyDumper,
    Theme,
} from "arktsx.ui"
import { FrameData } from "arktsx.graphics"
import { registerGav1Backend } from "arktsx.video-codec-gav1"
import { collectExternalComponentIds } from "./externalUrls"
import { MeasureProfile, PROFILE_THEME_DARK } from "./profileJson"
import { parseTreeDump, TreeDumpError } from "./treeDump"
import { MeasureVerdict, STATUS_ASSESS_ERROR, STATUS_CRASH, STATUS_EMPTY, STATUS_OK, STATUS_PARSE_ERROR, summarizeVerdict, verdictToJSON } from "./verdict"

const MIN_SETTLE_MS: int = 1000
const MAX_SETTLE_MS: int = 5000
// Matches the sweep's default: a semantics string shorter than this means the
// case rendered nothing worth judging.
const EMPTY_THRESHOLD: int = 40

/** Flat artifact/case name: basename without extension ("cases/01-buttons.json" -> "01-buttons"). */
export function flatName(path: string): string {
    let name = path
    const slash = name.lastIndexOf("/")
    if (slash >= 0) name = name.substring(slash + 1)
    const dot = name.lastIndexOf(".")
    if (dot > 0) name = name.substring(0, dot)
    return name
}

function themeFor(name: string): Theme {
    return name === PROFILE_THEME_DARK ? A2UIThemeDark : A2UIThemeLight
}

/** Entry: assess one case file under one profile. Exits the process. */
export function runAssess(
    profile: MeasureProfile,
    caseFile: string,
    outDir: string,
    themeOverride: string | undefined,
    judgeFlag: boolean
): void {
    const caseName = flatName(caseFile)
    const theme = themeOverride !== undefined && themeOverride.length > 0 ? themeOverride : profile.theme
    const pngPath = `${outDir}/${caseName}.png`
    const treePath = `${outDir}/${caseName}.tree.json`

    const loaded = loadCase(caseFile)
    if (!loaded.ok) {
        emitVerdictLine(new MeasureVerdict(caseName, profile.profile, theme, STATUS_PARSE_ERROR, loaded.error,
            undefined, pngPath, treePath))
        new StdProcess.ProcessManager().exit(0)
        return
    }

    // Register the AV1 software decoder so the video-player case decodes like
    // the browser does. Registration is lazy, so an unused backend is free.
    registerGav1Backend()

    const streamSource = new StreamSource(new BlockingChunkReader())
    const themeObject = themeFor(theme)
    RunApplication((ctx: ApplicationContext) => A2uiStreamHost(ctx, streamSource, themeObject), {
        appTitle: "ui-measure",
        frameWidth: profile.frameWidth,
        frameHeight: profile.frameHeight,
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            control.setTestMode(true)
            new AssessDriver(
                caseName, loaded.messages, loaded.peakCount, streamSource,
                profile, theme, judgeFlag, pngPath, treePath,
                app, control, app.getDispatcher()
            ).start()
        },
    })
}

/** Entry: assess a grasp-style tree dump under one profile (L0 geometry). Exits the process. */
export function runAssessTree(
    profile: MeasureProfile,
    treeFile: string,
    outDir: string,
    themeOverride: string | undefined,
    judgeFlag: boolean
): void {
    const caseName = flatName(treeFile)
    const theme = themeOverride !== undefined && themeOverride.length > 0 ? themeOverride : profile.theme
    const treePath = `${outDir}/${caseName}.tree.json`

    const input = new CascadeInput(caseName)
    input.intent = profile.intent
    input.aestheticPreference = profile.aestheticPreference
    try {
        const dump = parseTreeDump(readFileSync(treeFile))
        input.boxes = dump.boxes
        input.screenW = dump.screenW
        input.screenH = dump.screenH
        for (let i = 0; i < dump.boxes.length; i++) {
            const id = dump.boxes[i].id
            if (id.length > 0 && input.componentIds.indexOf(id) < 0) {
                input.componentIds.push(id)
            }
        }
    } catch (failure) {
        const reason = failure instanceof TreeDumpError ? failure.message : `${failure}`
        emitVerdictLine(new MeasureVerdict(caseName, profile.profile, theme, STATUS_PARSE_ERROR, reason, undefined, "", treePath))
        new StdProcess.ProcessManager().exit(0)
        return
    }
    runDirectAssessment(caseName, profile, theme, STATUS_OK, "", input, "", treePath, judgeFlag)
}

/** Entry: assess a screenshot PNG under one profile (L1/L2 pixels). Exits the process. */
export function runAssessImage(
    profile: MeasureProfile,
    imageFile: string,
    outDir: string,
    themeOverride: string | undefined,
    judgeFlag: boolean
): void {
    const caseName = flatName(imageFile)
    const theme = themeOverride !== undefined && themeOverride.length > 0 ? themeOverride : profile.theme
    const pngPath = `${outDir}/${caseName}.png`

    let frame: PixelFrame | undefined = undefined
    try {
        const png = readFileBinarySync(imageFile)
        try {
            frame = pixelFrameFromPng(png)
        } finally {
            png.close()
        }
    } catch (_read) {
        frame = undefined
    }
    if (frame === undefined) {
        emitVerdictLine(new MeasureVerdict(caseName, profile.profile, theme, STATUS_PARSE_ERROR,
            "image: not a decodable PNG", undefined, pngPath, ""))
        new StdProcess.ProcessManager().exit(0)
        return
    }

    const input = new CascadeInput(caseName)
    input.intent = profile.intent
    input.aestheticPreference = profile.aestheticPreference
    input.frame = frame
    input.screenW = frame.width.toDouble()
    input.screenH = frame.height.toDouble()
    input.jpegBase64 = jpegBase64OfFrame(frame)
    runDirectAssessment(caseName, profile, theme, STATUS_OK, "", input, pngPath, "", judgeFlag)
}

/** Run the cascade without a UI loop (tree/image inputs) and emit one verdict. */
function runDirectAssessment(
    caseName: string,
    profile: MeasureProfile,
    theme: string,
    status: string,
    reason: string,
    input: CascadeInput,
    pngPath: string,
    treePath: string,
    judgeFlag: boolean
): void {
    const cascade = new AestheticsCascade(undefined, buildCascadeConfig(profile, judgeFlag))
    const exitCode = waitForCompletion(async (): Promise<int> => {
        try {
            const judgement = await cascade.assess(input)
            emitVerdictLine(new MeasureVerdict(caseName, profile.profile, theme, status, reason, judgement, pngPath, treePath))
            return 0
        } catch (failure) {
            emitVerdictLine(new MeasureVerdict(caseName, profile.profile, theme, STATUS_ASSESS_ERROR, `${failure}`, undefined, pngPath, treePath))
            return 1
        } finally {
            cascade.dispose()
            const frame = input.frame
            if (frame !== undefined) frame.rgba.close()
        }
    })
    new StdProcess.ProcessManager().exit(exitCode)
}

class AssessDriver {
    private readonly caseName: string
    private readonly messages: string[]
    private readonly peakCount: int
    private readonly source: StreamSource
    private readonly profile: MeasureProfile
    private readonly theme: string
    private readonly judgeFlag: boolean
    private readonly pngPath: string
    private readonly treePath: string
    private readonly app: ApplicationContext
    private readonly control: ApplicationControl
    private readonly dispatcher: Dispatcher
    private readonly externalIds: string[]

    constructor(
        caseName: string,
        messages: string[],
        peakCount: int,
        source: StreamSource,
        profile: MeasureProfile,
        theme: string,
        judgeFlag: boolean,
        pngPath: string,
        treePath: string,
        app: ApplicationContext,
        control: ApplicationControl,
        dispatcher: Dispatcher
    ) {
        this.caseName = caseName
        this.messages = messages
        this.peakCount = peakCount
        this.source = source
        this.profile = profile
        this.theme = theme
        this.judgeFlag = judgeFlag
        this.pngPath = pngPath
        this.treePath = treePath
        this.app = app
        this.control = control
        this.dispatcher = dispatcher
        this.externalIds = collectExternalComponentIds(messages)
    }

    start(): void {
        for (let i = 0; i < this.peakCount; i++) this.source.reader.push(this.messages[i])
        this.dispatcher.setTimeout(() => this.drainPeak(), 50)
    }

    private drainPeak(): void {
        this.control.getFrameDataThen((_f: FrameData | undefined, _sem: string | undefined) => {
            if (!this.source.reader.isDrained()) {
                this.dispatcher.setTimeout(() => { this.drainPeak() }, 0)
                return
            }
            waitQuiescentThen(this.control, this.dispatcher, freshQuiesceState(), () => { this.capturePeak() }, 0, MIN_SETTLE_MS, MAX_SETTLE_MS)
            return
        })
    }

    private capturePeak(): void {
        this.control.getFrameDataThen((frame: FrameData | undefined, sem: string | undefined) => {
            const semantics = sem ?? ""
            const status = classifyStatus(semantics)
            const reason = status === STATUS_OK ? "" : firstLine(semantics)

            let pngWritten = false
            let pngBuffer: DirectBuffer | undefined = undefined
            if (frame !== undefined && status !== STATUS_CRASH) {
                try {
                    ensureDirSync(parentDir(this.pngPath))
                    // Encode once: the same buffer is written to disk below and
                    // decoded for pixel analysis later, so the frame is never
                    // rasterized twice (and the readback path's cached Data is
                    // never released while still referenced).
                    pngBuffer = frame.toPNG()
                    writeBufferToFile(this.pngPath, pngBuffer)
                    pngWritten = true
                } catch (e) {
                    console.log(`[UI-MEASURE] artifact png failed ${this.caseName}: ${e}`)
                    if (pngBuffer !== undefined) {
                        pngBuffer.close()
                        pngBuffer = undefined
                    }
                    pngWritten = false
                }
            }

            const input = new CascadeInput(this.caseName)
            input.intent = this.profile.intent
            input.aestheticPreference = this.profile.aestheticPreference

            const root = this.control.getRootComponentNode()
            let cropRect: double[] | undefined = undefined
            let externalBoxes: MeasuredBox[] = []
            if (root !== undefined) {
                try {
                    ensureDirSync(parentDir(this.treePath))
                    writeFileSync(this.treePath, ComponentHierarchyDumper.dumpHierarchy(root))
                } catch (e) {
                    console.log(`[UI-MEASURE] artifact tree failed ${this.caseName}: ${e}`)
                }
                const scope = collectCaseScope(root, "root")
                if (scope !== undefined) {
                    // Components that load external URLs (images, video, audio, web
                    // views, map tiles) render nondeterministically in CI, so they are
                    // kept out of the assessment input (geometry and citation alike).
                    const kept: MeasuredBox[] = []
                    for (let i = 0; i < scope.boxes.length; i++) {
                        const box = scope.boxes[i]
                        if (this.isExternalId(box.id)) {
                            externalBoxes.push(box)
                        } else {
                            kept.push(box)
                            if (box.id.length > 0 && input.componentIds.indexOf(box.id) < 0) {
                                input.componentIds.push(box.id)
                            }
                        }
                    }
                    input.boxes = kept
                    input.screenW = scope.screenW
                    input.screenH = scope.screenH
                    cropRect = scope.windowRect
                }
            }

            const png = pngBuffer
            if (frame !== undefined && pngWritten && status !== STATUS_CRASH && png !== undefined) {
                try {
                    const full = pixelFrameFromPng(png)
                    if (full !== undefined) {
                        if (cropRect !== undefined) {
                            // Judge the case's on-screen rect, not the whole window;
                            // the artifact PNG above stays the full frame.
                            const cropped = cropPixelFrame(
                                full, cropRect[0].toInt(), cropRect[1].toInt(), cropRect[2].toInt(), cropRect[3].toInt())
                            if (cropped !== undefined) {
                                input.frame = cropped
                                // The crop is either a fresh buffer (release the source now)
                                // or `full` itself on a full-cover rect (released after assess).
                                if (cropped !== full) full.rgba.close()
                            } else {
                                // Empty intersection: the crop never happened — release the source.
                                full.rgba.close()
                            }
                        } else {
                            input.frame = full
                        }
                        // Property narrowing does not survive this scope — bind the local.
                        const assessed = input.frame
                        if (assessed !== undefined) {
                            // Blank external regions so L1 pixel metrics ignore them too.
                            maskExternalBoxes(assessed, externalBoxes)
                            input.screenW = assessed.width.toDouble()
                            input.screenH = assessed.height.toDouble()
                            // The JPEG is only consumed by the L3 vision judge.
                            if (this.profile.layers.l3 || this.judgeFlag) {
                                input.jpegBase64 = jpegBase64OfFrame(assessed)
                            }
                        }
                    }
                } finally {
                    png.close()
                    pngBuffer = undefined
                }
            }

            const cascade = new AestheticsCascade(this.app.getHttpClient(), buildCascadeConfig(this.profile, this.judgeFlag))
            const self = this
            // Stable locals for the async closure below (mirrors `self` for `this`).
            const finalStatus = status
            const finalReason = reason
            this.dispatcher.setTimeoutAsync(async (): Promise<void> => {
                try {
                    const judgement = await cascade.assess(input)
                    self.emitVerdict(new MeasureVerdict(self.caseName, self.profile.profile, self.theme,
                        finalStatus, finalReason, judgement, self.pngPath, self.treePath))
                    self.finish(0)
                } catch (failure) {
                    self.emitVerdict(new MeasureVerdict(self.caseName, self.profile.profile, self.theme,
                        STATUS_ASSESS_ERROR, `${failure}`, undefined, self.pngPath, self.treePath))
                    self.finish(1)
                } finally {
                    cascade.dispose()
                    const assessed = input.frame
                    if (assessed !== undefined) assessed.rgba.close()
                }
            }, 0)
        }, { captureSemantics: true })
    }

    private emitVerdict(verdict: MeasureVerdict): void {
        emitVerdictLine(verdict)
    }

    private isExternalId(id: string): boolean {
        for (let i = 0; i < this.externalIds.length; i++) {
            const external = this.externalIds[i]
            // The walker disambiguates repeated template ids as `id#2`, `id#3`…
            if (id === external || id.startsWith(external + "#")) return true
        }
        return false
    }

    private finish(code: int): void {
        this.control.exitApp(code)
        new StdProcess.ProcessManager().exit(code)
    }
}

function emitVerdictLine(verdict: MeasureVerdict): void {
    console.log("[UI-MEASURE] " + verdictToJSON(verdict))
    console.log(summarizeVerdict(verdict))
}

function buildCascadeConfig(profile: MeasureProfile, judgeFlag: boolean): CascadeConfig {
    const config = new CascadeConfig()
    config.runL0 = profile.layers.l0
    config.runL1 = profile.layers.l1
    config.runL2 = profile.layers.l2
    config.runL3 = profile.layers.l3 || judgeFlag
    config.ignoreGates = profile.ignoreGates ||
        Process.current().getEnv("AESTHETICS_IGNORE_GATES") === "1"
    const judge = profile.judge
    if (judge !== undefined) {
        config.judge = visionJudgeConfigFromValues(
            judge.model,
            Process.current().getEnv(judge.apiKeyEnv),
            judge.endpoint)
    } else if (judgeFlag) {
        config.judge = visionJudgeConfigFromEnv()
    }
    // Empty paths fall back to the cascade's vendored-weight defaults.
    config.l2ParamPath = Process.current().getEnv("AESTHETICS_L2_PARAM")
    config.l2BinPath = Process.current().getEnv("AESTHETICS_L2_BIN")
    return config
}

function classifyStatus(semantics: string): string {
    if (semantics.indexOf("Application crashed") >= 0) return STATUS_CRASH
    if (semantics.length < EMPTY_THRESHOLD) return STATUS_EMPTY
    return STATUS_OK
}

function firstLine(text: string): string {
    const nl = text.indexOf("\n")
    let line = nl >= 0 ? text.substring(0, nl) : text
    if (line.length > 160) line = line.substring(0, 160)
    return line
}

function parentDir(path: string): string {
    const slash = path.lastIndexOf("/")
    return slash >= 0 ? path.substring(0, slash) : "."
}

/** Zero the on-screen rects of external components in the judged frame (transparent RGBA). */
function maskExternalBoxes(frame: PixelFrame, boxes: MeasuredBox[]): void {
    for (let i = 0; i < boxes.length; i++) {
        const box = boxes[i]
        clearFrameRect(frame, box.x.toInt(), box.y.toInt(), box.width.toInt(), box.height.toInt())
    }
}

function clearFrameRect(frame: PixelFrame, x: int, y: int, width: int, height: int): void {
    let x0 = x
    if (x0 < 0) x0 = 0
    if (x0 > frame.width) x0 = frame.width
    let y0 = y
    if (y0 < 0) y0 = 0
    if (y0 > frame.height) y0 = frame.height
    let x1 = x + width
    if (x1 < x0) x1 = x0
    if (x1 > frame.width) x1 = frame.width
    let y1 = y + height
    if (y1 < y0) y1 = y0
    if (y1 > frame.height) y1 = frame.height
    const w = x1 - x0
    const h = y1 - y0
    if (w <= 0 || h <= 0) return
    const rgba = frame.rgba
    // One zeroed row copied into each destination row — O(h) native copies
    // instead of O(w*h) per-pixel writes.
    const zeroRow = new DirectBuffer(w * 4)
    for (let col = 0; col < w; col++) {
        zeroRow.writeInt32(col * 4, 0)
    }
    const stride = frame.width * 4
    const rowBytes = w * 4
    for (let row = 0; row < h; row++) {
        rgba.copyFrom(zeroRow, 0, (y0 + row) * stride + x0 * 4, rowBytes)
    }
    zeroRow.close()
}
