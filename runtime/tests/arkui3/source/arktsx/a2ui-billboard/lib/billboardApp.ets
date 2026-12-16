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
import { OnChange, RunEffect, TimeAnimation, contextNode, periodicAnimation, remember, rememberAnimatedState, scheduleCallback } from 'arkui.incremental.runtime'
import {
    Alignment,
    ApplicationContext,
    ApplicationControl,
    Column as ArkColumn,
    ComponentNode,
    ComponentType,
    Layer,
    OnGrasp,
    RunApplication,
    SizePolicy,
    Text,
    WindowMode,
    WindowMonitor,
    getGraspProxyEnv,
    layoutProblemsReport,
} from "arktsx.ui"
import { FrameData, Key, KeyboardEvent, KeyboardEventType } from "arktsx.graphics"
import { AestheticsCascade, AestheticsWalker, AestheticViolation, CascadeConfig, CascadeInput, JudgeFinding, JudgementReport, axisName, repairPrompt, severityName } from "arktsx.aesthetics"
import { DirectBuffer, Dispatcher, ensureDirSync, existsSync, PipeWaiter, Process, usleep, writeBufferToFile, writeFileSync } from "arktsx.io"
import { Libc } from "arktsx.libc"
import { HttpClient } from "arktsx.http-client"
import {
    ResponseMode,
    DynamicValue,
    LLMConfig,
    RequestOptions,
    SmartyInteractiveStream,
    Surface,
    SurfaceServerActionCallback,
    SurfaceState,
    TickerScheduler,
    connectReaderToSurfaceManager,
    createSurfaceActionCallbackFromWriter,
    currentSurfaceManager,
} from "arktsx.a2ui"
import { currentSlideTheme } from "arktsx.preso"
import { BILLBOARD_CATALOG_ID } from "./billboardCatalog"
import { BillboardSurfaceRoot } from "./billboardSurface"
import { billboardServerUrl } from "./config"
import { BillboardChannels, BillboardLlmSettings, ChannelConfigDialog, LlmSettingsDialog, billboardConfigVisible, billboardSettingsVisible } from "./channels"
import {
    BillboardBackground,
    BillboardBackgroundOptions,
} from "./components/background"
import {
    BillboardClock,
    BillboardClockOptions,
    BillboardMarquee,
    BillboardMarqueeOptions,
} from "./components/signage"
import {
    BillboardKicker,
    BillboardKickerOptions,
} from "./components/text"

// The billboard application: connects to smarty as a billboard (endpoint path
// + init `client` info), renders the streamed A2UI surfaces with the billboard
// catalog, and shows an attract screen while no surface is live. The stream is
// created and connected from the plain launcher — coroutine scopes may not be
// created inside a remember scope, so the app component only reads it.

const MAX_CONNECT_ATTEMPTS: int = 20
const BASE_CONNECT_DELAY_MS: double = 1000.0
const MAX_CONNECT_DELAY_MS: double = 30000.0

/**
 * Mutable window session state shared between the launcher's onInitApp/onKeyDown
 * handlers and the app component's OnGrasp command. Owned by the launcher as a
 * local (not module scope — the "no module-level mutable let" rule) and passed
 * into BillboardApp so OnGrasp can drive the window without reaching into module
 * globals. The launcher is the only writer of `control` (onInitApp); the
 * fullscreen flag is written by onKeyDown (F) and OnGrasp ({fullscreen}).
 */
export class BillboardWindow {
    control: ApplicationControl | undefined = undefined
    fullscreen: boolean = true

    /** Set fullscreen vs windowed (and record the flag) on the secondary screen. */
    requestFullscreen(fullscreen: boolean): void {
        this.fullscreen = fullscreen
        this.control?.requestWindowMode(
            fullscreen ? WindowMode.Fullscreen : WindowMode.Floating,
            undefined,
            WindowMonitor.Secondary.valueOf())
    }

    /** Pull keyboard focus to the window (no-op until onInitApp sets `control`). */
    focusFrame(): void {
        this.control?.focusFrame()
    }
}

/** The `client` object sent in the smarty init message — how the billboard identifies itself beyond the endpoint path. */
export function makeBillboardClientInfo(): jsonx.JsonElement {
    const info = new jsonx.JsonElement()
    info.setElement("type", jsonx.JsonElement.createString("billboard"))
    info.setElement("catalog", jsonx.JsonElement.createString(BILLBOARD_CATALOG_ID))
    const screen = new jsonx.JsonElement()
    screen.setElement("width", jsonx.JsonElement.createInteger(1920))
    screen.setElement("height", jsonx.JsonElement.createInteger(1080))
    info.setElement("screen", screen)
    return info
}

/** The digit 0-9 a key selects, or -1 for a non-digit key (both the top row and the numpad). */
function channelDigitFor(key: Key): int {
    switch (key) {
        case Key.Number0: return 0
        case Key.Number1: return 1
        case Key.Number2: return 2
        case Key.Number3: return 3
        case Key.Number4: return 4
        case Key.Number5: return 5
        case Key.Number6: return 6
        case Key.Number7: return 7
        case Key.Number8: return 8
        case Key.Number9: return 9
        case Key.Numpad0: return 0
        case Key.Numpad1: return 1
        case Key.Numpad2: return 2
        case Key.Numpad3: return 3
        case Key.Numpad4: return 4
        case Key.Numpad5: return 5
        case Key.Numpad6: return 6
        case Key.Numpad7: return 7
        case Key.Numpad8: return 8
        case Key.Numpad9: return 9
        default: return -1
    }
}

/** Most layout errors reported per slide — the prompt needs the pattern, not every instance. */
const MAX_REPORTED_LAYOUT_ERRORS: int = 12

// ---------------------------------------------------------------------------
// Aesthetics upgrade-loop dumps
//
// One file per run × channel under ~/.local/share/Billboard/aesthetics/ so
// consecutive upgrade iterations can be diffed: every judge iteration appends
// a block with the scores, the reasoning (violations + layout errors), the
// upgrade suggestion sent to smarty, and the generated commands, separated by
// a dash line to make iteration boundaries stand out.
//
// Opt-in: nothing is written unless BILLBOARD_AESTHETICS_DUMP=1 — the judge
// feedback loop itself always runs, only the on-disk dumps are gated. Every
// written dump (text and screenshot) is announced in the log.
// ---------------------------------------------------------------------------

const AESTHETICS_DUMP_SEPARATOR: string = "-----------------"

function twoDigitStamp(value: int): string {
    return value < 10 ? "0" + value.toString() : value.toString()
}

function aestheticsDumpTimestamp(date: Date): string {
    return date.getFullYear().toString() + "-" + twoDigitStamp(date.getMonth() + 1) + "-" + twoDigitStamp(date.getDate()) +
        " " + twoDigitStamp(date.getHours()) + ":" + twoDigitStamp(date.getMinutes()) + ":" + twoDigitStamp(date.getSeconds())
}

/** Stamp identifying this app launch — the "run" part of the dump file name. */
function formatAestheticsRunStamp(date: Date): string {
    return date.getFullYear().toString() + twoDigitStamp(date.getMonth() + 1) + twoDigitStamp(date.getDate()) +
        "-" + twoDigitStamp(date.getHours()) + twoDigitStamp(date.getMinutes()) + twoDigitStamp(date.getSeconds())
}

const aestheticsRunStamp: string = formatAestheticsRunStamp(new Date())

/**
 * Mutable state for the aesthetics loop — the per-channel iteration counters,
 * the accumulated dump text, the judge's quiet-window clocks and the window
 * control for screenshots. A launcher-owned instance (created in
 * [launchBillboardApp] and threaded in as a parameter, the way `stream` and
 * `channels` are): ArkTS keeps mutable state on class instances, not at module
 * scope, and a module global would pin the control handle and the dump history
 * for the whole process even across an app restart.
 */
export class BillboardAestheticsState {
    /** Window control for iteration screenshots — assigned in onInitApp. */
    control: ApplicationControl | undefined = undefined
    /** Iteration counter per channel — the loop's convergence step number. */
    readonly iterationByChannel: Map<string, int> = new Map<string, int>()
    /** Accumulated dump text per channel — rewritten whole on every iteration. */
    readonly dumpTextByChannel: Map<string, string> = new Map<string, string>()
    /** When the channel's slide last delivered a ui_update — the judge's stream-quiet clock. */
    readonly lastSlideBumpMs: Map<string, long> = new Map<string, long>()
    /** The newest slideVersion seen per channel — older deferral chains abandon on it. */
    readonly judgeLatestVersion: Map<string, int> = new Map<string, int>()
}

function aestheticsDumpDir(): string {
    return Process.current().getEnv("HOME") + "/.local/share/Billboard/aesthetics"
}

/**
 * Whether iteration dumps are written — BILLBOARD_AESTHETICS_DUMP=1, off by
 * default. Read per call (not a module const) so it stays a plain env lookup
 * with no init-order assumptions; the flag only gates the on-disk dumps, the
 * judge loop runs either way.
 */
function aestheticsDumpEnabled(): boolean {
    return Process.current().getEnv("BILLBOARD_AESTHETICS_DUMP") == "1"
}

/** Severity-descending copy of the report's violations — repairPrompt's order. */
function violationsBySeverity(report: JudgementReport): AestheticViolation[] {
    const sorted = report.violations.slice()
    for (let i = 0; i < sorted.length; i++) {
        for (let j = i + 1; j < sorted.length; j++) {
            if (sorted[j].severity.valueOf() > sorted[i].severity.valueOf()) {
                const swapped = sorted[i]
                sorted[i] = sorted[j]
                sorted[j] = swapped
            }
        }
    }
    return sorted
}

function formatAestheticsScores(report: JudgementReport): string {
    let text = "SCORES\n"
    text += `  composite: ${report.composite.toFixed(2)} | coverage: ${report.coverage.toFixed(2)} | saturation: ${report.meanSaturation.toFixed(2)} | neural prior: ${report.neuralPrior.toFixed(2)}\n`
    const axes: string[] = []
    for (const axis of report.axes.keys()) {
        const value = report.axes.get(axis)
        if (value !== undefined) {
            axes.push(`${axis}=${value.toFixed(2)}`)
        }
    }
    text += `  axes: ${axes.length > 0 ? axes.join(" ") : "(none)"}\n`
    text += `  gates tripped: ${report.gatesTripped.length > 0 ? report.gatesTripped.join(", ") : "(none)"}\n`
    const layers: string[] = []
    for (const layer of report.layers.keys()) {
        const status = report.layers.get(layer)
        if (status !== undefined) {
            layers.push(`${layer}=${status}`)
        }
    }
    text += `  layers: ${layers.length > 0 ? layers.join(", ") : "(none)"}\n`
    return text
}

/**
 * Layout-error lines that name a text string its slot could not fit. Counted
 * separately in the dump's reasoning: a crop is a scored violation whose only
 * repair is a shorter string (the slot's size is fixed), so the operator reads
 * the penalty as its own line next to the aesthetic findings instead of hunting
 * it inside the error list. Same phrasing the server splits on (narrative.ts
 * isTextOverflowLine).
 */
function textCropPenaltyCount(layoutErrors: string): int {
    if (layoutErrors.length === 0) return 0
    const lines = layoutErrors.split("\n")
    let count: int = 0
    for (let i = 0; i < lines.length; i++) {
        if (lines[i].includes(" is cropped ") || lines[i].includes("needs more lines than allowed")) count++
    }
    return count
}

function formatAestheticsReasoning(report: JudgementReport, layoutErrors: string): string {
    let text = "REASONING\n"
    const sorted = violationsBySeverity(report)
    for (let i = 0; i < sorted.length; i++) {
        const violation = sorted[i]
        text += `  [${axisName(violation.axis)}/${severityName(violation.severity)}] ${violation.componentId}: ${violation.observed} (rule: ${violation.rule}; expected: ${violation.expected})\n`
    }
    for (let i = 0; i < report.judgeFindings.length; i++) {
        const finding = report.judgeFindings[i]
        text += `  [${axisName(finding.axis)}/${severityName(finding.severity)}] ${finding.id}: ${finding.observed} (rule: ${finding.rule}; expected: ${finding.expected})\n`
    }
    if (sorted.length === 0 && report.judgeFindings.length === 0) {
        text += "  (no aesthetic violations)\n"
    }
    text += "  layout errors:\n"
    if (layoutErrors.length > 0) {
        const lines = layoutErrors.split("\n")
        for (let i = 0; i < lines.length; i++) {
            text += `    ${lines[i]}\n`
        }
    } else {
        text += "    (none)\n"
    }
    const cropPenalty = textCropPenaltyCount(layoutErrors)
    if (cropPenalty > 0) {
        text += `  text-crop penalty: ${cropPenalty.toString()} cropped string(s) — scored violation(s); the repair is to shorten the text, not to resize it\n`
    }
    return text
}

function formatAestheticsCommands(report: JudgementReport): string {
    let text = "GENERATED COMMANDS\n"
    let commandIndex = 0
    const sorted = violationsBySeverity(report)
    for (let i = 0; i < sorted.length; i++) {
        commandIndex++
        text += `  ${commandIndex.toString()}. ${sorted[i].directive}\n`
    }
    for (let i = 0; i < report.judgeFindings.length; i++) {
        commandIndex++
        text += `  ${commandIndex.toString()}. ${report.judgeFindings[i].directive}\n`
    }
    if (commandIndex === 0) {
        text += "  (none)\n"
    }
    return text
}

function indentLines(text: string, indentation: string): string {
    const lines = text.split("\n")
    const indented: string[] = []
    for (let i = 0; i < lines.length; i++) {
        if (lines[i].length > 0) {
            indented.push(indentation + lines[i])
        }
    }
    return indented.join("\n")
}

/** Indentation repeated `times` over — the pretty printer's depth padding. */
function repeatIndent(unit: string, times: int): string {
    let text = ""
    for (let i = 0; i < times; i++) {
        text += unit
    }
    return text
}

/**
 * Re-indent compact JSON for the dump: whitespace is only ever inserted
 * between tokens, never inside string literals (the inString/escaped pair
 * skips over quoted content), so the output is formatting-equivalent to the
 * input and consecutive iterations diff cleanly line by line.
 */
function prettyPrintJsonText(text: string): string {
    let out = ""
    let depth: int = 0
    let inString: boolean = false
    let escaped: boolean = false
    for (let i = 0; i < text.length; i++) {
        const ch = text.charAt(i).toString()
        if (inString) {
            out += ch
            if (escaped) {
                escaped = false
            } else if (ch === "\\") {
                escaped = true
            } else if (ch === "\"") {
                inString = false
            }
            continue
        }
        if (ch === "\"") {
            inString = true
            out += ch
            continue
        }
        if (ch === "{" || ch === "[") {
            const next = i + 1 < text.length ? text.charAt(i + 1).toString() : ""
            if (next === "}" || next === "]") {
                out += ch + next // empty container stays inline: {} / []
                i++
            } else {
                depth++
                out += ch + "\n" + repeatIndent("  ", depth)
            }
            continue
        }
        if (ch === "}" || ch === "]") {
            depth--
            out += "\n" + repeatIndent("  ", depth) + ch
            continue
        }
        if (ch === ",") {
            out += ",\n" + repeatIndent("  ", depth)
            continue
        }
        if (ch === ":") {
            out += ": "
            continue
        }
        out += ch
    }
    return out
}

/**
 * Save the currently displayed frame next to the dump — the visual state this
 * iteration judged. Fire-and-forget: like the text dump, a failed capture
 * must never break the upgrade loop.
 */
function captureAestheticsScreenshot(aesthetics: BillboardAestheticsState, path: string): void {
    const control = aesthetics.control
    if (control === undefined) {
        console.error(`[billboard] aesthetics screenshot skipped (no window control): ${path}`)
        return
    }
    control.getFrameData().then((frame: FrameData | undefined): void => {
        if (frame === undefined) {
            console.error(`[billboard] aesthetics screenshot unavailable: ${path}`)
            return
        }
        // The buffer owns native PNG bytes with no finalizer — close it on
        // every path, including a failed write (disk full, permissions),
        // or each failed capture leaks a frame-sized buffer.
        let png: DirectBuffer | undefined = undefined
        try {
            png = frame.toPNG()
            writeBufferToFile(path, png)
            console.log(`[billboard] aesthetics screenshot: ${path}`)
        } catch (error) {
            console.error(`[billboard] aesthetics screenshot write failed: ${error}`)
        } finally {
            png?.close()
        }
    }).catch((e: Object): void => {
        console.error(`[billboard] aesthetics screenshot capture failed: ${e}`)
    })
}

/**
 * Append one iteration to the channel's dump file. Dumping must never break
 * the upgrade loop — write failures are logged and swallowed. Off unless
 * BILLBOARD_AESTHETICS_DUMP=1: a disabled call is a no-op (no file, no
 * screenshot, no iteration counter movement).
 */
function dumpAestheticsIteration(
    aesthetics: BillboardAestheticsState,
    channel: int,
    slideVersion: int,
    boxesCount: int,
    report: JudgementReport,
    layoutErrors: string,
    suggestion: string,
    feedbackSent: boolean,
    a2uiCommands: string | undefined
): void {
    if (!aestheticsDumpEnabled()) return
    const channelKey = channel.toString()
    const iteration = (aesthetics.iterationByChannel.get(channelKey) ?? 0) + 1
    aesthetics.iterationByChannel.set(channelKey, iteration)
    const screenshotName = `run-${aestheticsRunStamp}-channel-${channelKey}-it${iteration.toString()}.png`
    let block = `${AESTHETICS_DUMP_SEPARATOR}\n`
    block += `# iteration ${iteration.toString()} · ${aestheticsDumpTimestamp(new Date())} · channel ${channelKey} · slide v${slideVersion.toString()} · ${boxesCount.toString()} boxes · feedback ${feedbackSent ? "sent" : "not sent"}\n`
    block += `  screenshot: ${screenshotName}\n\n`
    block += formatAestheticsScores(report) + "\n"
    block += formatAestheticsReasoning(report, layoutErrors) + "\n"
    block += "UPGRADE SUGGESTION (repair prompt)\n" + indentLines(suggestion, "  ") + "\n\n"
    block += formatAestheticsCommands(report) + "\n"
    // The ui_update that rendered the slide this iteration judged — i.e. the
    // commands the previous iteration's upgrade produced (for iteration 1, the
    // initial generation). Diffing this section across consecutive blocks shows
    // what each upgrade actually changed in the component tree.
    if (a2uiCommands !== undefined && a2uiCommands.length > 0) {
        block += "A2UI COMMANDS (ui_update that rendered this slide)\n" + indentLines(prettyPrintJsonText(a2uiCommands), "  ") + "\n"
    } else {
        block += "A2UI COMMANDS (ui_update that rendered this slide)\n  (not captured)\n"
    }
    const text = (aesthetics.dumpTextByChannel.get(channelKey) ?? "") + block
    aesthetics.dumpTextByChannel.set(channelKey, text)
    const directory = aestheticsDumpDir()
    try {
        if (!existsSync(directory)) {
            ensureDirSync(directory)
        }
        const path = `${directory}/run-${aestheticsRunStamp}-channel-${channelKey}.txt`
        writeFileSync(path, text)
        console.log(`[billboard] aesthetics dump: ${path} (iteration ${iteration.toString()})`)
    } catch (error) {
        console.error(`[billboard] aesthetics dump write failed: ${error}`)
    }
    captureAestheticsScreenshot(aesthetics, `${directory}/${screenshotName}`)
}

/**
 * Aesthetic rules the feedback loop temporarily ignores: the walker resolves
 * the animated/transparent signage backdrops as plain white (every themed text
 * then "fails" wcag-contrast) and the catalog components carry intrinsic gaps
 * off the theme steps (spacing-on-grid) that the generator cannot author away —
 * together they burned every repair cycle on slides that looked fine. Ignored
 * rules keep their place in the dump; they never reach the repair prompt.
 * Mirrored by filterIgnoredAestheticFeedback in smarty's billboard/prompt.ts —
 * remove both when the walker resolves real backdrops.
 */
function isIgnoredAestheticRule(rule: string): boolean {
    return rule === "wcag-contrast" || rule === "spacing-on-grid"
}

/** The report with the ignored rules' violations and judge findings removed — the copy repairPrompt runs on. */
export function reportWithoutIgnoredRules(report: JudgementReport): JudgementReport {
    const violations: AestheticViolation[] = []
    for (let i = 0; i < report.violations.length; i++) {
        if (!isIgnoredAestheticRule(report.violations[i].rule)) violations.push(report.violations[i])
    }
    const findings: JudgeFinding[] = []
    for (let i = 0; i < report.judgeFindings.length; i++) {
        if (!isIgnoredAestheticRule(report.judgeFindings[i].rule)) findings.push(report.judgeFindings[i])
    }
    return new JudgementReport(
        report.screenId,
        report.profile,
        report.axes,
        violations,
        findings,
        report.judgeSummary,
        report.discardedFindings,
        report.neuralPrior,
        report.coverage,
        report.meanSaturation,
        report.gatesTripped,
        report.composite,
        report.layers
    )
}

/** The judge's quiet window: a slide still streaming (a chunk every few
 *  frames) is judged once per chunk, which feedback-storms the server's
 *  repair budget and dumps a screenshot per component arrival. Only a board
 *  that has been quiet this long earns a judgement. */
const JUDGE_QUIET_MS: int = 2000

/** Upper bound on quiet-window deferrals in frames, so a slow- or
 *  not-ticking board still gets judged in bounded time. */
const JUDGE_QUIET_FRAME_CAP: int = 120

/**
 * Feedback loop: judge the laid-out slide with the aesthetics module (L0
 * geometry only — cheap, no models) and report the repair prompt *and* the
 * layout errors the framework found in the rendered surface back to smarty,
 * which folds them into the next channel generation. The loop converges the
 * slide toward the scorecard's "beautiful" band and toward one that fits, one
 * generation at a time.
 *
 * The two are independent: a slide can be well spaced and still overflow its
 * canvas (that is how `[LAYOUT_ERROR]` reports are produced — see
 * `layoutProblemsReport`), so both travel in the same action and earn one
 * regeneration rather than two.
 */
function judgeBillboardSlide(aesthetics: BillboardAestheticsState, node: ComponentNode, stream: SmartyInteractiveStream, channel: int, slideVersion: int): void {
    const bumpKey = channel.toString()
    aesthetics.lastSlideBumpMs.set(bumpKey, Date.now().toLong())
    aesthetics.judgeLatestVersion.set(bumpKey, slideVersion)
    judgeWhenQuiet(aesthetics, node, stream, channel, slideVersion, JUDGE_QUIET_FRAME_CAP)
}

/** Wait out the stream: walk the tree only once this channel's ui_updates have
 *  gone quiet (or the frame cap spent). Superseded chains — a newer version
 *  arrived meanwhile — abandon without judging. */
function judgeWhenQuiet(aesthetics: BillboardAestheticsState, node: ComponentNode, stream: SmartyInteractiveStream, channel: int, slideVersion: int, quietFrames: int): void {
    const bumpKey = channel.toString()
    if ((aesthetics.judgeLatestVersion.get(bumpKey) ?? slideVersion) > slideVersion) return
    const lastBump = aesthetics.lastSlideBumpMs.get(bumpKey)
    if (lastBump !== undefined && quietFrames > 0 && Date.now().toLong() - lastBump < JUDGE_QUIET_MS) {
        scheduleCallback(() => { judgeWhenQuiet(aesthetics, node, stream, channel, slideVersion, quietFrames - 1) })
        return
    }
    // The raw ui_update that rendered this slide, captured before any retries
    // so the dump records exactly the message this judgement walks. The feed
    // (channel 0) rides the plain 'billboard' surface id.
    const a2uiCommands = stream.lastSurfaceJson.get(channel === 0 ? "billboard" : `billboard-channel-${channel}`)
    const boxes = AestheticsWalker.collect(node)
    if (boxes.length <= 1) return
    const layoutErrors = reportedLayoutErrors(node)
    const input = new CascadeInput("billboard-channel")
    input.boxes = boxes
    input.screenW = 1920.0
    input.screenH = 1080.0
    // Billboard density scale — preso gutter/gap tokens, so L0 thresholds match
    // the signage design space rather than a phone screen.
    input.spacingSteps = [4, 8, 12, 16, 24, 32]
    const config = new CascadeConfig()
    config.runL0 = true
    config.runL1 = false
    config.runL2 = false
    config.runL3 = false
    const cascade = new AestheticsCascade(undefined, config)
    cascade.assess(input).then((report: JudgementReport): void => {
        // The repair prompt carries only actionable findings; a slide whose
        // whole judgement is ignored rules sends no aesthetic feedback at all.
        // The dump still records the full report.
        const actionable = reportWithoutIgnoredRules(report)
        const hasSuggestions = actionable.violations.length > 0 || actionable.judgeFindings.length > 0
        const suggestions = hasSuggestions ? repairPrompt(actionable) : ""
        const feedbackSent = hasSuggestions || layoutErrors.length > 0
        dumpAestheticsIteration(aesthetics, channel, slideVersion, boxes.length, report, layoutErrors, suggestions, feedbackSent, a2uiCommands)
        if (!feedbackSent) return
        const context = new Map<string, DynamicValue>()
        if (hasSuggestions) context.set("suggestions", suggestions)
        if (layoutErrors.length > 0) context.set("layoutErrors", layoutErrors)
        stream.sendAction('judgeBillboard', context).catch((e: Object): void => {
            console.error(`[billboard] judgeBillboard send failed: ${e}`)
        })
    }).catch((e: Object): void => {
        console.error(`[billboard] aesthetics assessment failed (channel=${channel.toString()} v=${slideVersion.toString()}): ${e}`)
    })
}

/**
 * The rendered surface's layout errors, named the way the orchestrator can act
 * on them and clipped to a prompt-sized list. Read on the settled frame, next
 * to the aesthetics walk — a violation is only meaningful once layout ran.
 *
 * An overflow cascades: once a node does not fit its parent, every descendant
 * is re-reported as "exceeds the constraints" with a collapsed remaining
 * budget ("height 25 > -7"). Those echoes bury the one actionable line — the
 * top of the chain — and burn the prompt's error budget, so each chain keeps
 * only its top: a line whose parent already has a kept line is an echo of
 * that overflow, not a new problem.
 */
function reportedLayoutErrors(node: ComponentNode): string {
    const reports = layoutProblemsReport(node)
    if (reports.length === 0) return ""
    const kept: string[] = []
    const reportedNodes: int[] = []
    for (let i = 0; i < reports.length; i++) {
        const line = reports[i]
        if (line.includes("exceeds the constraints") && reportedNodes.indexOf(layoutErrorParentId(line)) >= 0) continue
        kept.push(line)
        const nodeId = layoutErrorNodeId(line)
        if (nodeId >= 0) reportedNodes.push(nodeId)
    }
    const shown = kept.length > MAX_REPORTED_LAYOUT_ERRORS
        ? kept.slice(0, MAX_REPORTED_LAYOUT_ERRORS).concat([`… and ${kept.length - MAX_REPORTED_LAYOUT_ERRORS} more`])
        : kept
    return shown.join("\n")
}

/** Node id a layout-error line names (`child #63 …` / `node #63 …`), or -1. */
function layoutErrorNodeId(line: string): int {
    const childAt = line.indexOf("child #")
    if (childAt >= 0) return digitsAt(line, childAt + 7)
    const nodeAt = line.indexOf("node #")
    if (nodeAt >= 0) return digitsAt(line, nodeAt + 6)
    return -1
}

/** Parent id a layout-error line names (`… parent #59 …`), or -1. */
function layoutErrorParentId(line: string): int {
    const parentAt = line.indexOf("parent #")
    if (parentAt < 0) return -1
    return digitsAt(line, parentAt + 8)
}

/** The integer starting at `start`, or -1 when no digit sits there. */
function digitsAt(text: string, start: int): int {
    let value = 0
    let index = start
    while (index < text.length) {
        const code = text.charCodeAt(index)
        if (code < 48 || code > 57) break
        value = value * 10 + (code - 48)
        index++
    }
    return index === start ? -1 : value
}


async function connectWithRetry(stream: SmartyInteractiveStream, llmConfig: LLMConfig, options: RequestOptions): Promise<void> {
    // A blocking usleep in this async continuation would stall the coroutine
    // thread while the attract screen is already animating — delay() suspends
    // instead (same backoff shape as SmartyInteractiveStream.tryReconnect).
    const waiter = PipeWaiter.create()
    // @SuppressWarnings("redundant-non-null-assertion")
    const delayDispatcher = waiter === undefined ? undefined : new Dispatcher(waiter!, undefined, undefined)
    let attempt: int = 0
    while (attempt < MAX_CONNECT_ATTEMPTS) {
        attempt++
        try {
            await stream.connect(llmConfig, options)
            console.log("[billboard] connected to smarty")
            return
        } catch (e) {
            const delay = Math.min(BASE_CONNECT_DELAY_MS * Math.pow(2, attempt - 1), MAX_CONNECT_DELAY_MS)
            console.error(`[billboard] connect attempt ${attempt} failed: ${e}; retrying in ${delay}ms`)
            if (delayDispatcher !== undefined) {
                await delayDispatcher.delay(Double.toInt(delay))
            } else {
                // Dispatcher unavailable (PipeWaiter.create failed) — a rare
                // path; block rather than spin hot retries.
                usleep(Double.toInt(delay) * 1000)
            }
        }
    }
    console.error("[billboard] giving up connecting — attract screen stays up")
}

/** Attract screen while disconnected or before the first surface arrives — dogfoods the billboard catalog. */
@memo
function BillboardAttractScreen(serverUrl: string): void {
    const backgroundOptions = new BillboardBackgroundOptions()
    backgroundOptions.background = "aurora"
    BillboardBackground(backgroundOptions) {
        ArkColumn({
            contentGap: 40,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            alignment: Alignment.Center,
        }) {
            const kickerOptions = new BillboardKickerOptions()
            kickerOptions.text = "SMARTY BILLBOARD"
            BillboardKicker(kickerOptions)
            BillboardClock(new BillboardClockOptions())
            const marqueeOptions = new BillboardMarqueeOptions()
            marqueeOptions.content = "smarty signage · " + serverUrl
            BillboardMarquee(marqueeOptions)
        }
    }
}

/** Channel placeholder while the agent's first surface is still being generated. */
@memo
function BillboardGeneratingCounter(): void {
    const theme = currentSlideTheme()
    // `count` increments every 1000 ms; `startNow: true` is required — a bare
    // rememberAnimatedState is created paused and never calls onStart, so the
    // counter froze a few ticks after the placeholder appeared.
    const tick = rememberAnimatedState((): TimeAnimation<string> => periodicAnimation(1000, (count: long): string => {
        return "Preparing content · " + count.toString() + "s"
    }), true)
    Text(tick.value, {
        fontSize: theme.subtitleSize,
        color: theme.textPrimary,
        fontFamily: theme.fontFamily,
    })
}

@memo
function BillboardChannelPlaceholder(channels: BillboardChannels): void {
    const channel = channels.channelFor(channels.activeChannel.value)
    const prompt = channel !== undefined ? channel.prompt.value : ''
    const backgroundOptions = new BillboardBackgroundOptions()
    backgroundOptions.background = "aurora"
    BillboardBackground(backgroundOptions) {
        ArkColumn({
            contentGap: 40,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            alignment: Alignment.Center,
        }) {
            // The server could not reach its model. Counting up "PREPARING
            // CONTENT" forever is the one thing this screen must not do then: a
            // slide that cannot arrive looks exactly like a slow one. Say what is
            // wrong instead, and scroll the reason — it names the endpoint and what
            // to check.
            //
            // Read here rather than in the enclosing body: this lambda is the scope
            // that renders the reason, so it is the scope that must subscribe to it.
            const llmError = channels.lastLlmError.value
            const failing = llmError.length > 0
            const kickerOptions = new BillboardKickerOptions()
            kickerOptions.text = failing
                ? "CHANNEL " + channels.activeChannel.value.toString() + " · NO LANGUAGE MODEL"
                : "CHANNEL " + channels.activeChannel.value.toString() + " · PREPARING CONTENT"
            BillboardKicker(kickerOptions)
            // The counter only means something while a slide is actually coming.
            if (!failing) {
                BillboardGeneratingCounter()
            }
            const marqueeOptions = new BillboardMarqueeOptions()
            marqueeOptions.content = failing ? llmError : prompt
            BillboardMarquee(marqueeOptions)
        }
    }
}

@memo
function BillboardSurfaces(serverUrl: string, channels: BillboardChannels, stream: SmartyInteractiveStream, aesthetics: BillboardAestheticsState): void {
    const manager = currentSurfaceManager()
    // Reactive: surfaceIds is replaced on create/delete, so the attract screen
    // swaps out the moment the first surface arrives.
    const ids = manager.surfaceIds.value
    if (ids.length === 0) {
        BillboardAttractScreen(serverUrl)
        return
    }
    // One surface owns the screen at a time. In feed mode (activeChannel <= 0)
    // that is the deterministic 'billboard' surface; in channel mode it is the
    // active channel's own surface (`billboard-channel-<N>`), so a late delivery
    // from a channel the viewer has left never renders. This avoids stacking the
    // feed surface under the agent's appended surfaces, and lets Space / digit 0
    // round-trip back to the feed.
    let targetId = ids[ids.length - 1]
    if (channels.activeChannel.value <= 0) {
        for (const id of ids) {
            if (id === 'billboard') {
                targetId = id
                break
            }
        }
    } else {
        // Channel mode: while the new slide is generating, show the placeholder
        // (with the elapsed counter) immediately — never leave the previous
        // slide frozen on screen while the LLM composes.
        if (channels.generating.value) {
            BillboardChannelPlaceholder(channels)
            return
        }
        // The active channel's surface, named by channel number. A late delivery
        // from a channel the viewer switched away from goes to a different
        // surface id, so scanning "newest" here would render stale content —
        // select the active channel's surface explicitly instead.
        const wanted = `billboard-channel-${channels.activeChannel.value}`
        let agentSurface: string | undefined = undefined
        for (const id of ids) {
            if (id === wanted) {
                agentSurface = id
                break
            }
        }
        if (agentSurface === undefined) {
            BillboardChannelPlaceholder(channels)
            return
        }
        targetId = agentSurface
    }
    ArkColumn({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        Surface(targetId)
    }
    // Judge the laid-out slide on every new delivery — slideVersion bumps in
    // onSurfaceUpdated when the active channel's slide components arrive. RunEffect
    // owns the dependency tracking (no manual dedupe marker), and the callback
    // defers the walk to a settled frame.
    const node = contextNode<ComponentNode>(ComponentType.ComponentNode, "BillboardSurfaces")
    RunEffect(channels.slideVersion.value, (version: int): void => {
        if (version === 0) return // no slide delivered yet — the first delivery bumps it
        // The feed is channel 0 to the server's repair routing and the dumps;
        // the client-side "no channel yet" -1 normalizes to it here.
        const channel = channels.activeChannel.value <= 0 ? 0 : channels.activeChannel.value
        judgeBillboardSlide(aesthetics, node, stream, channel, version)
    })
}

/**
 * The billboard app root. Roots itself in a `BillboardSurfaceRoot` (a surface
 * manager that carries the billboard catalog from birth), connects the smarty
 * stream to the surface pipeline, and renders streamed surfaces full-bleed.
 *
 * The channel state, the LLM settings, the window and the aesthetics-loop
 * state are the **caller's**: [launchBillboardApp] builds them outside the
 * memo scope — their MutableState fields need a state manager — and hands
 * them in, which is what lets the window-level key handler mutate the same
 * state this renders.
 *
 * This does not install a theme. `BillboardSurfaceRoot` installs the billboard
 * theme for everything below it, and the surface's own theme from the server
 * layers over that. */
@memo
export function BillboardApp(serverUrl: string, stream: SmartyInteractiveStream, channels: BillboardChannels, settings: BillboardLlmSettings, window: BillboardWindow, aesthetics: BillboardAestheticsState): void {
    const onServerAction = remember((): SurfaceServerActionCallback => createSurfaceActionCallbackFromWriter(stream, false))
    // Re-request OS keyboard focus whenever a dialog closes — backdrop click,
    // Apply, Escape, or a digit channel switch. The dialog's focused TextField
    // is disposed with the dialog, leaving the window with no inner focused
    // node, so the next F/digit keypress would be swallowed until the user
    // clicks the window. These watch the module-level flags (aliased by
    // `channels.configVisible` / `settings.visible`), so every close path is
    // covered reactively.
    OnChange(billboardConfigVisible.value, (visible: boolean): void => {
        if (!visible) window.focusFrame()
    })
    OnChange(billboardSettingsVisible.value, (visible: boolean): void => {
        if (!visible) window.focusFrame()
    })
    // The A2UI theme carries the inner styles extended components look up
    // (e.g. ThemeStyle("Flow", "Column")); billboard components install their
    // own preso themes internally on top of it.
    // BillboardSurfaceRoot installs the billboard theme and builds a, which carries the
    // BillboardSurfaceManager, which carries the billboard catalog from its // constructor — nothing to register here.
    BillboardSurfaceRoot(onServerAction) {
        // Clear the generating flag the moment the channel slide's components
        // arrive, so the placeholder swaps back to the real slide.
        currentSurfaceManager().onSurfaceUpdated = (surfaceId: string): void => {
            // Only the ACTIVE surface clears the placeholder: a late delivery
            // from a channel the viewer has switched away from lands on
            // `billboard-channel-<other>` and must not clear the flag (or bump
            // the judge) for the channel now on screen. The feed (channel 0)
            // rides the `billboard` surface — it is judged like any channel
            // slide, because it is the screen the viewer is actually watching:
            // an un-judged feed never enters the repair loop and its crops and
            // empty regions would sit on screen forever.
            // The feed is channel 0 on the wire but starts life as -1 ("no
            // channel yet") — both render the 'billboard' surface (see
            // BillboardSurfaces), so both must bump the judge here.
            const activeSurface = channels.activeChannel.value <= 0
                ? "billboard"
                : `billboard-channel-${channels.activeChannel.value}`
            if (surfaceId === activeSurface) {
                channels.generating.value = false
                // The model answered, so whatever was wrong is not wrong now.
                channels.lastLlmError.value = ''
                // Signal a fresh delivery so BillboardSurfaces re-judges the
                // slide (the convergence loop's re-score step).
                channels.slideVersion.value += 1
            }
        }
        connectReaderToSurfaceManager(stream, false)
        // Grasp programmability (chat-app pattern): `grasp json {endpoint,key,
        // model}` sets the LLM settings and applies them to smarty, just like
        // the S dialog's Apply. Only string fields that are present are changed;
        // the response reports how many were applied.
        OnGrasp((data: jsonx.JsonElement): jsonx.JsonElement | undefined => {
            let applied: int = 0
            let settingsApplied: int = 0

            // LLM settings (endpoint/key/model) — the same fields the S dialog's
            // Apply edits, so the server config and the dialog stay in sync.
            let e = data.tryGetElement("endpoint")
            if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString) {
                settings.endpoint.value = e.asString()
                applied++
                settingsApplied++
            }
            e = data.tryGetElement("key")
            if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString) {
                settings.key.value = e.asString()
                applied++
                settingsApplied++
            }
            e = data.tryGetElement("model")
            if (e !== undefined && e.jsonType === jsonx.JsonType.JsonString) {
                settings.model.value = e.asString()
                applied++
                settingsApplied++
            }
            if (settingsApplied > 0) {
                settings.apply(stream)
            }

            // Channel control: {"channel": N} switches (0 = feed, 1-9 = a channel
            // agent). Adding {"prompt": "..."} programs that channel's prompt
            // (persisted) before the switch.
            const channelElem = data.tryGetElement("channel")
            let channelNumber: int = -1
            if (channelElem !== undefined && channelElem.jsonType === jsonx.JsonType.JsonNumber) {
                channelNumber = channelElem.tryAsLong()?.toInt() ?? -1
            }
            const promptElem = data.tryGetElement("prompt")
            if (promptElem !== undefined && promptElem.jsonType === jsonx.JsonType.JsonString) {
                const channel = channels.channelFor(channelNumber)
                if (channel !== undefined) {
                    channel.prompt.value = promptElem.asString()
                    applied++
                }
            }
            if (channelNumber >= 0 && channelNumber <= 9 && (channelNumber === 0 || channels.channelFor(channelNumber) !== undefined)) {
                channels.switchTo(stream, channelNumber)
                applied++
            }

            // Window mode: {"fullscreen": true|false} flips fullscreen vs windowed.
            const fullscreenElem = data.tryGetElement("fullscreen")
            if (fullscreenElem !== undefined) {
                const fullscreenType = fullscreenElem.jsonType
                if (fullscreenType === jsonx.JsonType.JsonTrue || fullscreenType === jsonx.JsonType.JsonFalse) {
                    window.requestFullscreen(fullscreenType === jsonx.JsonType.JsonTrue)
                    applied++
                }
            }

            const response = new jsonx.JsonElement()
            response.setElement("applied", jsonx.JsonElement.createInteger(applied))
            response.setElement("channel", jsonx.JsonElement.createInteger(channels.activeChannel.value))
            response.setElement("fullscreen", jsonx.JsonElement.createBoolean(window.fullscreen))
            return response
        })
        // Channel keys (C/S/Space/digits) are handled at the window level
        // (launchBillboardApp) so they fire regardless of inner focus.
        BillboardSurfaces(serverUrl, channels, stream, aesthetics)
        // Channel configuration dialog overlays the live surface.
        Layer({}) {
            ChannelConfigDialog(channels)
            LlmSettingsDialog(settings, stream)
        }
    }
}

/** Plain launcher: owns the stream (created outside any memo scope) and runs the app. The connect supervisor starts in onInitApp once the state manager is up. */
export function launchBillboardApp(): void {
    Libc.initCrashHandlers()
    const httpClient = new HttpClient()
    const stream = new SmartyInteractiveStream(billboardServerUrl(), httpClient, true)
    stream.clientInfo = makeBillboardClientInfo()
    // The judge/dump loop's mutable state, built alongside the stream it
    // reads — threaded into BillboardApp and assigned the window control in
    // onInitApp (see BillboardAestheticsState for why it is not module-level).
    const aesthetics = new BillboardAestheticsState()
    // The raw ui_update capture feeds only the aesthetics dumps — pay the
    // per-message stringify only when they are on.
    stream.captureSurfaceJson = aestheticsDumpEnabled()
    // Channel/LLM settings state is created in onInitApp (the state manager is
    // only live once the app starts) and shared with the window-level key
    // handler below, which must route channel keys regardless of inner focus.
    // Declared before the stream wiring because that callback reads `channels`.
    let channels: BillboardChannels | undefined = undefined
    let settings: BillboardLlmSettings | undefined = undefined
    // The server could not reach its LLM. It keeps the session open — the fault
    // is the endpoint's, and reconnecting to smarty neither fixes it nor tells
    // anyone — so the reason is shown on the channel instead of being swallowed.
    stream.onLlmError = (code: string, message: string): void => {
        console.error(`[billboard] LLM error (${code}): ${message}`)
        scheduleCallback((): void => {
            const current = channels
            if (current !== undefined) {
                current.lastLlmError.value = message
            }
        })
    }
    const url = billboardServerUrl()
    // Billboards run fullscreen on the secondary screen (the TV, not the
    // operator's own display — a kiosk is meant to be glanced at, not worked
    // on); F toggles back to a window, ESC exits.
    const window = new BillboardWindow()
    RunApplication((_context: ApplicationContext): void => { BillboardApp(url, stream, channels!, settings!, window, aesthetics) }, {
        appTitle: "Billboard",
        frameWidth: 1920,
        frameHeight: 1080,
        // Grasp observability: key presses and screen become JSON-inspectable
        // through the grasp proxy when GRASP_PROXY is set.
        graspUrl: getGraspProxyEnv(),
        headless: Process.current().getEnv("HEADLESS") == "1",
        // The stream's parked coroutines outlive the window — hard-exit on
        // deinit so closing the billboard actually ends the process.
        onDeinitApp: (app: ApplicationContext): void => {
            console.log("[billboard] deinit — window closed, exiting process")
            new StdProcess.ProcessManager().exit(0)
        },
        onKeyDown: (event: KeyboardEvent): void => {
            // Key releases reach root handlers too — act on presses only, or F
            // fires twice per keypress.
            if (event.type != KeyboardEventType.Down) return
            // While a dialog is open, only Escape acts: it closes the dialog.
            // Everything else (F, C, S, channel digits) is swallowed so typing
            // in a dialog's TextField never toggles fullscreen or switches
            // channel. This runs before focus dispatch, so it also covers keys
            // typed while a field is focused.
            if (billboardConfigVisible.value || billboardSettingsVisible.value) {
                if (event.key == Key.Escape) {
                    billboardConfigVisible.value = false
                    billboardSettingsVisible.value = false
                    event.consume()
                }
                return
            }
            if (event.key == Key.F) {
                window.requestFullscreen(!window.fullscreen)
                event.consume()
            } else if (event.key == Key.Escape) {
                new StdProcess.ProcessManager().exit(0)
            } else if (channels !== undefined && settings !== undefined) {
                // Channel keys live here (a root handler) so they fire
                // regardless of inner focus — including when a disposed dialog
                // field lingers as the focused node, which would otherwise
                // swallow the digit as a text append. C opens the config
                // dialog; S opens settings; Space/digit 0 is the feed; digits
                // 1-9 switch to a registered channel's agent. The `!` narrows
                // the `let` closure vars the guard above already checked
                // (ArkTS does not smart-cast captured `let`s into the body).
                if (event.key == Key.C) {
                    channels!.toggleConfig()
                    event.consume()
                } else if (event.key == Key.R) {
                    // Regenerate on demand: the same switch the refresh timer
                    // makes, so the viewer does not wait out the interval.
                    channels!.refresh(stream)
                    event.consume()
                } else if (event.key == Key.S) {
                    settings!.toggle()
                    event.consume()
                } else if (event.key == Key.Space) {
                    channels!.switchTo(stream, 0)
                    event.consume()
                } else {
                    const digit = channelDigitFor(event.key)
                    if (digit === 0 || (digit > 0 && channels!.channelFor(digit) !== undefined)) {
                        channels!.switchTo(stream, digit)
                        channels!.configVisible.value = false
                        event.consume()
                    }
                }
            }
        },
        onInitApp: (app: ApplicationContext, control: ApplicationControl): void => {
            window.control = control
            aesthetics.control = control
            if (aestheticsDumpEnabled()) {
                console.log(`[billboard] aesthetics dump enabled (BILLBOARD_AESTHETICS_DUMP=1): ${aestheticsDumpDir()}`)
            }
            // The state manager is up here (and this runs outside the memo
            // scope), so create the channel and LLM state once and hand it to
            // both the app component and the window-level key handler above.
            const storage = app.getPersistentStorage()
            channels = new BillboardChannels(storage)
            settings = new BillboardLlmSettings(storage)
            // Judge a slide only when the server asks: its daemon sends
            // `request_aesthetics` once a slide's stream completes, and this bumps
            // the judge signal so BillboardSurfaces scores the settled board.
            // Requests from a channel the viewer has switched away from carry a
            // different surface id and are ignored.
            const channelState = channels!
            stream.onRequestAesthetics = (surfaceId: string): void => {
                if (surfaceId !== `billboard-channel-${channelState.activeChannel.value}`) return
                channelState.judgeRequest.value += 1
            }
            // Connect here — the connection lifecycle now matches the app's.
            // The state manager is up, so read the saved LLM config through the
            // settings API (not the env); onInitApp runs outside the memo scope,
            // so connectWithRetry's coroutine scope is safe here.
            const llmConfig: LLMConfig = {
                endpoint: storage.get("billboardEndpoint", ""),
                key: storage.get("billboardApiKey", ""),
                model: storage.get("billboardModel", ""),
            }
            connectWithRetry(stream, llmConfig, { stream: true, respond: ResponseMode.A2UI })
            // Grab keyboard focus on start so C/S/digit keys work without a
            // click. Deferred like the fullscreen request below: at init the
            // window is not registered yet and focusFrame would throw.
            app.getDispatcher().setTimeout((): void => {
                scheduleCallback((): void => {
                    window.focusFrame()
                })
            }, 100)
            // The rotator (and any Ticker) needs a scheduler — without one the
            // billboard app itself would never rotate slides.
            const dispatcher = app.getDispatcher()
            const scheduler: TickerScheduler = {
                setInterval: (callback: () => void, intervalMs: int): int => dispatcher.setInterval(callback, intervalMs),
                clearInterval: (id: int): void => dispatcher.clearInterval(id),
            }
            SurfaceState.scheduler = scheduler
            // Fullscreen is requested from the init event, NOT from options:
            // windowMode in options applies during composition and aborts with
            // "prohibited to modify a state when updating a call tree". The
            // request itself must also be deferred — at init the window list
            // is not registered yet and requestWindowMode throws RangeError.
            if (Process.current().getEnv("BILLBOARD_FULLSCREEN") == "1") {
                app.getDispatcher().setTimeout((): void => {
                    scheduleCallback((): void => {
                        window.requestFullscreen(true)
                    })
                }, 100)
            }
        },
    })
}
