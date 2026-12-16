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
 * `--score-aesthetics`: run the deck in a window (non-fullscreen) and show the
 * active slide's aesthetic score as a semitransparent top-left overlay. A slide
 * is scored lazily — on first open, asynchronously on the dispatcher — so the
 * deck never sweeps through every slide at startup.
 */

import { memo } from "arkui.incremental.runtime.annotations"
import { MutableState, RunEffect, mutableState, rememberMutableState, scheduleCallback } from "arkui.incremental.runtime"
import { Canvas, ColorAlphaType, ColorType, Image, Paint, PaintMode, PointerEvent, Rect, RoundedRectangle, SamplingMode } from "arktsx.graphics"
import { ImageInfoExt } from "arktsx.graphics/extensions"
import { renderBadEnergyOverlayPng } from "arktsx.aesthetics"
import {
    Alignment,
    ApplicationContext,
    ApplicationControl,
    ApplicationOptions,
    CanvasCore,
    Column,
    Color,
    Container,
    indents,
    Row,
    RunApplication,
    Selectable,
    SizePolicy,
    Text,
    Theme,
    UseStyle,
    VerticalAlignment,
    WindowMode,
    getGraspProxyEnv,
} from "arktsx.ui"
import { Base64, DirectBuffer, Dispatcher, Process, ensureDirSync, writeBinarySync } from "arktsx.io"
import { HttpClientInterface } from "arktsx.http-client"
import { PresoDeck, PresoSlide } from "./deck"
import { FullscreenMode } from "./fullscreen"
import { SlideCursor } from "./presentation"
import { DeckPlayer, presoSwipeOptions, PresoPlayerState } from "./player"
import { SlideTransitionKind } from "./transition"
import { VisionConfig } from "./visionConfig"
import {
    AestheticsCascade,
    AestheticViolation,
    BadEnergyRegion,
    CascadeConfig,
    CascadeInput,
    JudgeFinding,
    badEnergyMap,
    dumpToBoxes,
    pyramidTableauRgba,
    graphSpectrum,
    pixelFrameFromPng,
    severityName,
    waveletProfile,
} from "arktsx.aesthetics"

const OVERLAY_AXES: string[] = ["alignment", "spacing", "contrast", "balance", "symmetry", "density", "color"]

/**
 * The spectral prototypes (λ₂ / β / wavelet concentration) — a separate
 * signal source from the cascade axes, shown in the scorecard as a readout
 * but never folded into the composite. Kept experimental on purpose: see the
 * module note's "fridge" discussion.
 */
class SpectralScore {
    /** Algebraic connectivity λ₂ of the layout proximity graph (0 = balkanized). */
    readonly connectivity: double
    /** Growth exponent β of the Laplacian spectrum (grid ≈ +1, chain ≈ +2). */
    readonly decay: double
    /** Level-1 Haar concentration (0 = uniform/jitter, 1 = peaked/periodic). */
    readonly concentration: double

    constructor(connectivity: double, decay: double, concentration: double) {
        this.connectivity = connectivity
        this.decay = decay
        this.concentration = concentration
    }
}

/** The L3 vision judge's on-demand result (undefined until the 🤖 button runs). */
class JudgeScore {
    /** The judge's one-sentence summary of the screen. */
    readonly summary: string
    /** The judge's findings rendered as bullet lines ("" = none). */
    readonly findings: string

    constructor(summary: string, findings: string) {
        this.summary = summary
        this.findings = findings
    }
}

/** One slide's composite plus the measured axis scores; composite < 0 means "not scored yet". */
class SlideScore {
    readonly title: string
    readonly composite: double
    readonly axes: Map<string, double>
    readonly spectral: SpectralScore | undefined
    /** The violations rendered as a Markdown bulleted list ("" = none). */
    readonly violationsMarkdown: string
    /** Wavelet bad-energy zones in frame pixels (empty = clean / not computable). */
    readonly badEnergy: BadEnergyRegion[]
    /** The slide's Haar pyramid tableau (256×256 RGBA), drawn by the overlay. */
    readonly pyramid: DirectBuffer | undefined
    /** The remote LLM (L3) score, only once the 🤖 button has run it. */
    readonly judge: JudgeScore | undefined

    constructor(title: string, composite: double, axes: Map<string, double>, spectral: SpectralScore | undefined, violationsMarkdown: string, badEnergy: BadEnergyRegion[], judge: JudgeScore | undefined, pyramid: DirectBuffer | undefined = undefined) {
        this.title = title
        this.composite = composite
        this.axes = axes
        this.spectral = spectral
        this.violationsMarkdown = violationsMarkdown
        this.badEnergy = badEnergy
        this.judge = judge
        this.pyramid = pyramid
    }

    /** Copy with the LLM judge result attached, preserving every local field. */
    withJudge(judge: JudgeScore): SlideScore {
        return new SlideScore(this.title, this.composite, this.axes, this.spectral, this.violationsMarkdown, this.badEnergy, judge, this.pyramid)
    }
}

export interface ScoreAestheticsOptions {
    // @SuppressWarnings("optional-interface-property")
    theme?: Theme
    /** HTTP client for the L3 vision judge — provided by the host, never self-instantiated. */
    // @SuppressWarnings("optional-interface-property")
    httpClient?: HttpClientInterface
}

function placeholderScores(deck: PresoDeck): SlideScore[] {
    const out: SlideScore[] = []
    for (let i = 0; i < deck.slideCount; i++) {
        out.push(new SlideScore(deck.slideAt(i).title, -1.0, new Map<string, double>(), undefined, "", [], undefined))
    }
    return out
}

/** Run the deck windowed with a lazy scoring overlay in the corner. */
export function scoreDeckAesthetics(deck: PresoDeck, options?: ScoreAestheticsOptions): void {
    const resolved: ScoreAestheticsOptions = options ?? {}
    // Owned here so the ⚡ button, the `aestetics` console command (via
    // PresoPlayerState), and the canvas layer all drive one state.
    // The score-card overlay is OFF by default and turned on with the
    // `aestetics` console command (via PresoPlayerState.aestheticsOverlay).
    let showOverlay: MutableState<boolean> | undefined = undefined
    let showBadEnergy: MutableState<boolean> | undefined = undefined
    let playerState: PresoPlayerState | undefined = undefined
    let scores: MutableState<SlideScore[]> | undefined = undefined
    let localCascade: AestheticsCascade | undefined = undefined
    let judgeCascade: AestheticsCascade | undefined = undefined
    let control: ApplicationControl | undefined = undefined
    let dispatcher: Dispatcher | undefined = undefined
    const applicationOptions: ApplicationOptions = {
        appTitle: `${deck.title} — aesthetics`,
        frameWidth: deck.design.width,
        frameHeight: deck.design.height,
        // RunApplication merges no defaults: without an explicit graspUrl the
        // GRASP_PROXY env is silently ignored and the app never registers.
        graspUrl: getGraspProxyEnv(),
        onInitApp: (app: ApplicationContext, ctl: ApplicationControl): void => {
            control = ctl
            dispatcher = app.getDispatcher()
            scores = mutableState<SlideScore[]>(placeholderScores(deck))
            showOverlay = mutableState<boolean>(false)
            showBadEnergy = mutableState<boolean>(false)
            playerState = new PresoPlayerState(
                false,
                deck.slideCount,
                presoSwipeOptions(SlideTransitionKind.None, 0),
                showOverlay)
            // Bind the F-key fullscreen toggle to the platform, matching the
            // plain presentation path (run.ets) so fullscreen is not lost here.
            playerState!.fullscreen.attachApplier((on: boolean, screen: int): void => {
                ctl.requestWindowMode(on ? WindowMode.Fullscreen : WindowMode.Floating, undefined, screen)
            })
            // Local cascade (L0 + L1) runs automatically; the LLM judge (L3) is
            // token-expensive, so it lives in its own cascade gated to L3-only
            // and is driven by the 🤖 button, never the automatic slide-open scan.
            VisionConfig.load()
            const localConfig = new CascadeConfig()
            localConfig.runL3 = false
            localCascade = new AestheticsCascade(resolved.httpClient, localConfig)
            const judgeConfig = new CascadeConfig()
            judgeConfig.runL0 = false
            judgeConfig.runL1 = false
            judgeConfig.runL2 = false
            judgeConfig.runL3 = true
            // Persistent settings win; the environment fills the rest.
            judgeConfig.judge = VisionConfig.toJudgeConfig()
            judgeCascade = new AestheticsCascade(resolved.httpClient, judgeConfig)
        },
        onDeinitApp: (): void => {
            localCascade?.dispose()
            judgeCascade?.dispose()
            // The injected client is owned here; release its dispatcher on exit.
            resolved.httpClient?.shutdown()
        },
    }
    RunApplication((appContext: ApplicationContext): void => {
        ScoreAestheticsApp(deck, playerState!, scores!, localCascade!, judgeCascade!, control!, dispatcher!, showOverlay!, showBadEnergy!, resolved.theme)
    }, applicationOptions)
}

@memo
function ScoreAestheticsApp(
    deck: PresoDeck,
    playerState: PresoPlayerState,
    scores: MutableState<SlideScore[]>,
    cascade: AestheticsCascade,
    judgeCascade: AestheticsCascade,
    control: ApplicationControl,
    dispatcher: Dispatcher,
    showOverlay: MutableState<boolean>,
    showBadEnergy: MutableState<boolean>,
    theme: Theme | undefined
): void {
    // @memo re-reads every param as T | undefined — assert once into aliases.
    // @SuppressWarnings("redundant-non-null-assertion")
    const ctl: ApplicationControl = control!
    // @SuppressWarnings("redundant-non-null-assertion")
    const cascadeRef: AestheticsCascade = cascade!
    // @SuppressWarnings("redundant-non-null-assertion")
    const judgeRef: AestheticsCascade = judgeCascade!
    // @SuppressWarnings("redundant-non-null-assertion")
    const disp: Dispatcher = dispatcher!
    // Whether the bad-energy zones are painted over the slide (⚡ button and
    // the `aestetics` console command share this state).
    // @SuppressWarnings("redundant-non-null-assertion")
    const overlayState: MutableState<boolean> = showBadEnergy!
    const toggleBadEnergy: () => void = (): void => {
        overlayState.value = !overlayState.value
    }
    // Re-score the active slide on demand — the ↻ button forces a fresh
    // capture + assess, bypassing the "already scored" skip in RunEffect.
    const recompute: () => void = (): void => {
        const idx = playerState.cursor.value.slideIndex
        if (idx < 0 || idx >= deck.slideCount) return
        disp.setTimeout((): void => {
            scoreSlideAsync(deck, ctl, cascadeRef, scores, idx).catch((e: Error): void => {
                console.error(`[preso-aesthetics] slide ${idx} re-score failed: ${e.message}`)
            })
        }, 0)
    }
    // The 🤖 button: run the remote LLM judge (L3) once for the active slide.
    const llmScore: () => void = (): void => {
        const idx = playerState.cursor.value.slideIndex
        if (idx < 0 || idx >= deck.slideCount) return
        disp.setTimeout((): void => {
            scoreSlideLlm(deck, ctl, judgeRef, scores, idx).catch((e: Error): void => {
                console.error(`[preso-aesthetics] slide ${idx} LLM score failed: ${e.message}`)
            })
        }, 0)
    }
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        DeckPlayer({
            deck: deck,
            transition: SlideTransitionKind.None,
            transitionDurationMs: 0,
            fullscreen: FullscreenMode.Toggleable,
            state: playerState,
            tapToAdvance: false,
            showSlideNumber: false,
            showNavigator: false,
            theme: theme,
        })
        BadEnergyLayer(playerState.cursor, scores, showBadEnergy)
        if (showOverlay.value) {
            ScoreOverlay(playerState.cursor, scores, recompute, showBadEnergy, toggleBadEnergy, llmScore)
        }
    }
    RunEffect(playerState.cursor.value.slideIndex, (index: int): void => {
        if (index < 0 || index >= deck.slideCount) return
        const current = scores.value
        if (index < current.length && current[index].composite >= 0.0) return
        // Score lazily on the dispatcher; the score write hops back to the
        // render thread via scheduleCallback so the overlay re-renders.
        disp.setTimeout((): void => {
            scoreSlideAsync(deck, ctl, cascadeRef, scores, index).catch((e: Error): void => {
                console.error(`[preso-aesthetics] slide ${index} scoring failed: ${e.message}`)
            })
        }, 0)
    })
}

/**
 * The bad-energy zones painted over the running slide. Raw canvas drawing in
 * absolute frame pixels — region coordinates come from the slide capture and
 * must not pass through the layout system, which aligns children (Center by
 * default) and would reposition them.
 */
@memo
function BadEnergyLayer(
    cursor: MutableState<SlideCursor>,
    scores: MutableState<SlideScore[]>,
    showBadEnergy: MutableState<boolean>
): void {
    if (!showBadEnergy.value) return
    const index = cursor.value.slideIndex
    if (index < 0 || index >= scores.value.length) return
    const regions = scores.value[index].badEnergy
    if (regions.length === 0) return
    CanvasCore({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        zOrder: 150,
    }, (canvas: Canvas, rect: RoundedRectangle): void => {
        // State reads inside the draw callback keep the canvas reactive:
        // a re-score or slide change repaints the zones.
        if (!showBadEnergy.value) return
        const i = cursor.value.slideIndex
        if (i < 0 || i >= scores.value.length) return
        const current = scores.value[i]
        const zones = current.badEnergy
        const fill = Paint.make()
        fill.setMode(PaintMode.FILL)
        const outline = Paint.make()
        outline.setMode(PaintMode.STROKE)
        outline.setStrokeWidth(2f)
        try {
            for (let z: int = 0; z < zones.length; z++) {
                const r = zones[z]
                // Verdict colors: red = mush, orange = load deviation,
                // yellow = crowding, dim slate = plain content.
                let argb: int = 0x80607D8B.toInt()
                if (r.verdict == "unstructured") {
                    argb = 0xE6E0312D.toInt()
                } else if (r.verdict == "heavy") {
                    argb = 0xE6FF9A3C.toInt()
                } else if (r.verdict == "crowded") {
                    argb = 0xE6E6D426.toInt()
                }
                fill.setColor(argb)
                outline.setColor((0xFF000000 | (argb & 0xFFFFFF)).toInt())
                canvas.drawRect(r.minX.toFloat(), r.minY.toFloat(), r.maxX.toFloat(), r.maxY.toFloat(), fill)
                canvas.drawRect(r.minX.toFloat(), r.minY.toFloat(), r.maxX.toFloat(), r.maxY.toFloat(), outline)
            }
            // The slide's Haar pyramid tableau, bottom-right: the actual
            // decomposition the verdicts were computed over.
            const pyr = current.pyramid
            if (pyr !== undefined) {
                const w = rect.width
                const h = rect.height
                const side = 200f
                const left = w - side - 16f
                const top = h - side - 16f
                const info = ImageInfoExt.make(256, 256, ColorType.RGBA_8888, ColorAlphaType.UNPREMUL)
                const image = Image.makeRaster(info, pyr.asArrayBuffer(), 256 * 4)
                canvas.drawImageRect(
                    image,
                    Rect.create(0f, 0f, 256f, 256f),
                    Rect.create(left, top, left + side, top + side),
                    SamplingMode.empty(),
                    undefined,
                    false
                )
                image.close()
                const frame = Paint.make()
                frame.setColor(0xFF666666.toInt())
                frame.setMode(PaintMode.STROKE)
                frame.setStrokeWidth(1f)
                canvas.drawRect(left, top, left + side, top + side, frame)
                frame.close()
            }
        } finally {
            fill.close()
            outline.close()
        }
    })
}

/** Semitransparent top-left panel with the active slide's score. */
@memo
function ScoreOverlay(
    cursor: MutableState<SlideCursor>,
    scores: MutableState<SlideScore[]>,
    recompute: () => void,
    showBadEnergy: MutableState<boolean>,
    toggleBadEnergy: () => void,
    llmScore: () => void
): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        zOrder: 200,
    }) {
        // Inline `.value` reads (matching SlideNumberFooter) so a score write
        // re-runs this branch — no `const` snapshot of the array.
        if (cursor.value.slideIndex >= 0 && cursor.value.slideIndex < scores.value.length) {
            ScoreCard(scores.value[cursor.value.slideIndex], recompute, showBadEnergy, toggleBadEnergy, llmScore)
        }
    }
}

/** The corner panel body for one slide's score (or its "scoring…" placeholder). */
@memo
function ScoreCard(score: SlideScore, recompute: () => void, showBadEnergy: MutableState<boolean>, toggleBadEnergy: () => void, llmScore: () => void): void {
    const showViolations = rememberMutableState<boolean>(false)
    Container({
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        padding: indents(12, 14),
        alignment: Alignment.BottomRight,
    }) {
        // Reactive background: UseStyle re-applies when showViolations flips —
        // a plain `.value` read in the outer Container style is a frozen snapshot.
        // Fully opaque while the violations are open so the text stays legible;
        // translucent otherwise so the slide shows through the small card.
        UseStyle({ backgroundColor: showViolations.value ? Color.rgb(12, 14, 22) : Color.rgba(12, 14, 22, 200) })
        Column({
            widthPolicy: SizePolicy.Wrapped,
            heightPolicy: SizePolicy.Wrapped,
            contentGap: 4,
        }) {
            Row({
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped,
                contentGap: 8,
                verticalAlignment: VerticalAlignment.Center,
            }) {
                Text(score.title, { fontSize: 14, color: Color.rgb(200, 206, 220) })
                Container({
                    widthPolicy: SizePolicy.Wrapped,
                    heightPolicy: SizePolicy.Wrapped,
                    onClick: (event: PointerEvent): void => {
                        event.consume()
                        recompute()
                    },
                }) {
                    Text("↻", { fontSize: 15, color: Color.rgb(150, 168, 200) })
                }
                Container({
                    widthPolicy: SizePolicy.Wrapped,
                    heightPolicy: SizePolicy.Wrapped,
                    onClick: (event: PointerEvent): void => {
                        event.consume()
                        showViolations.value = !showViolations.value
                    },
                }) {
                    // ⚠ shows the violations; × hides them again.
                    Text(showViolations.value ? "×" : "⚠", { fontSize: 15, color: Color.rgb(220, 180, 120) })
                }
                Container({
                    widthPolicy: SizePolicy.Wrapped,
                    heightPolicy: SizePolicy.Wrapped,
                    onClick: (event: PointerEvent): void => {
                        event.consume()
                        toggleBadEnergy()
                    },
                }) {
                    // ⚡ paints the bad-energy zones over the slide (bright = on).
                    Text("⚡", { fontSize: 15, color: showBadEnergy.value ? Color.rgb(255, 120, 96) : Color.rgb(150, 168, 200) })
                }
                Container({
                    widthPolicy: SizePolicy.Wrapped,
                    heightPolicy: SizePolicy.Wrapped,
                    onClick: (event: PointerEvent): void => {
                        event.consume()
                        llmScore()
                    },
                }) {
                    // 🤖 runs the remote LLM judge once (token-expensive, on demand).
                    Text("🤖", { fontSize: 15, color: score.judge !== undefined ? Color.rgb(120, 220, 160) : Color.rgb(150, 168, 200) })
                }
            }
            if (score.composite < 0.0) {
                Text("scoring…", { fontSize: 15, color: Color.rgb(160, 168, 184) })
            } else {
                Text(`composite ${score.composite.toFixed(2)}`, { fontSize: 22, color: Color.rgb(120, 220, 200) })
                Text(axisLine(score.axes), { fontSize: 11, color: Color.rgb(170, 178, 196) })
                if (score.spectral !== undefined) {
                    Text(spectralLine(score.spectral!), { fontSize: 11, color: Color.rgb(150, 168, 200) })
                }
                if (score.badEnergy.length > 0) {
                    Text(`⚡ ${score.badEnergy.length} bad-energy zones`, { fontSize: 11, color: Color.rgb(255, 140, 120) })
                }
                if (score.judge !== undefined) {
                    const judge = score.judge!
                    if (judge.summary.length > 0) {
                        Text(`🤖 ${judge.summary}`, { fontSize: 11, color: Color.rgb(140, 210, 180) })
                    }
                    if (judge.findings.length > 0) {
                        Selectable() {
                            Text(judge.findings, { fontSize: 11, color: Color.rgb(185, 205, 185) })
                        }
                    }
                }
            }
            if (showViolations.value) {
                ViolationList(score.violationsMarkdown)
            }
        }
    }
}

/** The actionable-violation list, revealed by the ⚠ toggle. */
@memo
function ViolationList(text: string): void {
    if (text.length === 0) {
        Text("✓ no violations", { fontSize: 11, color: Color.rgb(120, 200, 150) })
        return
    }
    // Selectable so the actionable recommendations can be selected + copied.
    // Explicit `color` — the Markdown renderer's body text resolves to the
    // ambient theme's dark-blue foreground, which is unreadable on this card.
    Selectable() {
        Text(text, { fontSize: 11, color: Color.rgb(225, 230, 240) })
    }
}

function axisLine(axes: Map<string, double>): string {
    let line = ""
    for (let i = 0; i < OVERLAY_AXES.length; i++) {
        const value = axes.get(OVERLAY_AXES[i])
        if (i > 0) line += "  "
        line += `${OVERLAY_AXES[i].substring(0, 4)} ${value === undefined || value < 0.0 ? "--" : value.toFixed(2)}`
    }
    return line
}

/** One-line spectral readout (experimental — separate from the cascade axes). */
function spectralLine(spectral: SpectralScore): string {
    return `λ2 ${spectral.connectivity.toFixed(2)}  β ${spectral.decay.toFixed(2)}  wc ${spectral.concentration.toFixed(2)}`
}

/** Capture + score one slide, then publish the result into the shared array. */
async function scoreSlideAsync(
    deck: PresoDeck,
    control: ApplicationControl,
    cascade: AestheticsCascade,
    scores: MutableState<SlideScore[]>,
    index: int,
): Promise<void> {
    const slide = deck.slideAt(index)
    const frame = await control.getFrameData()
    if (frame === undefined) return
    const input = new CascadeInput(slide.id)
    input.screenW = deck.design.width.toDouble()
    input.screenH = deck.design.height.toDouble()
    const semantics = control.getScreenSemantics()
    if (semantics !== undefined && semantics.length > 0) {
        const boxes = dumpToBoxes(semantics)
        if (boxes.length > 0) {
            input.boxes = boxes
        }
    }
    const png = frame.toPNG()
    const pixelFrame = pixelFrameFromPng(png)
    png.close()
    if (pixelFrame !== undefined) {
        input.frame = pixelFrame
    }
    const report = await cascade.assess(input)
    const spectral = computeSpectral(input)
    const violationsMarkdown = violationsMarkdownText(report.violations)
    // Zones come from the still-open capture frame (boxes optional: the
    // tree only contributes the leak signature).
    const badMap = pixelFrame !== undefined ? badEnergyMap(pixelFrame, input.boxes) : undefined
    // @SuppressWarnings("redundant-non-null-assertion")
    const badEnergy: BadEnergyRegion[] = badMap !== undefined ? badMap!.regions : []
    const pyramid = pixelFrame !== undefined ? pyramidTableauRgba(pixelFrame) : undefined
    // @SuppressWarnings("redundant-non-null-assertion")
    console.log(`[preso-aesthetics] slide ${index} "${slide.title}": ${badEnergy.length} hotspots (p95=${badMap !== undefined ? badMap!.busynessP95.toFixed(0) : "n/a"})`)
    for (let i: int = 0; i < badEnergy.length; i++) {
        const r = badEnergy[i]
        console.log(`    zone ${i}: [${r.minX.toFixed(0)},${r.minY.toFixed(0)} ${r.width.toFixed(0)}x${r.height.toFixed(0)}] cells=${r.cells} verdict=${r.verdict} rough=${r.roughness.toFixed(2)} rhythm=${r.rhythm.toFixed(2)}`)
    }
    // Capture dump for offline inspection: the exact raster the map scored,
    // with the zone overlay painted on, into build/aesthetics-captures/.
    if (pixelFrame !== undefined && badMap !== undefined && Process.current().getEnv("AESTHETICS_DUMP_CAPTURES").length > 0) {
        // @SuppressWarnings("redundant-non-null-assertion")
        const overlay = renderBadEnergyOverlayPng(pixelFrame, badMap!)
        if (overlay !== undefined) {
            ensureDirSync("build/aesthetics-captures")
            const buffer = new DirectBuffer(overlay.writableData(), overlay.size, overlay)
            writeBinarySync(`build/aesthetics-captures/slide-${index.toString().padStart(2, "0")}.png`, buffer)
            buffer.close()
        }
    }
    // assess resolves off the render thread; hop back so the write re-renders.
    scheduleCallback((): void => {
        const updated = scores.value.slice()
        updated[index] = new SlideScore(slide.title, report.composite, report.axes, spectral, violationsMarkdown, badEnergy, updated[index].judge)
        scores.value = updated
        if (pixelFrame !== undefined) {
            pixelFrame.rgba.close()
        }
    })
}

/** Run the remote LLM judge (L3) once for one slide, on the 🤖 button. */
async function scoreSlideLlm(
    deck: PresoDeck,
    control: ApplicationControl,
    judgeCascade: AestheticsCascade,
    scores: MutableState<SlideScore[]>,
    index: int,
): Promise<void> {
    const slide = deck.slideAt(index)
    // FrameData is pooled: when the lazy auto-score still owns the slot, the
    // first capture can come back already recycled ("not active"). Encoding
    // immediately after acquisition avoids the window; one retry covers the
    // residual race.
    const scale = Math.min(1.0, 800.0 / deck.design.width.toDouble())
    const jpegBuffer = new DirectBuffer(1024 * 1024)
    let jpegSize: int = -1
    for (let attempt: int = 0; attempt < 2 && jpegSize < 0; attempt++) {
        const frame = await control.getFrameData()
        if (frame === undefined) break
        try {
            jpegSize = frame.toJPEGTo(jpegBuffer, 80, scale.toFloat())
        } catch (_inactiveFrame) {
            jpegSize = -1
        }
    }
    jpegBuffer.shrink(jpegSize > 0 ? jpegSize : 0)
    if (jpegSize <= 0) {
        jpegBuffer.close()
        throw new Error("no active frame to judge")
    }
    const input = new CascadeInput(slide.id)
    input.jpegBase64 = Base64.encodeBuffer(jpegBuffer)
    jpegBuffer.close()
    const report = await judgeCascade.assess(input)
    const judge = new JudgeScore(report.judgeSummary, judgeFindingsText(report.judgeFindings))
    scheduleCallback((): void => {
        const updated = scores.value.slice()
        updated[index] = updated[index].withJudge(judge)
        scores.value = updated
    })
}

/** Render each judge finding as one bullet line: severity + actionable directive. */
function judgeFindingsText(findings: JudgeFinding[]): string {
    let text = ""
    for (let i = 0; i < findings.length; i++) {
        const f = findings[i]
        const action = f.directive.length > 0 ? f.directive : `${f.rule}: ${f.expected}`
        text += `• ${severityName(f.severity)} — ${action}\n`
    }
    return text
}

/** Render each violation as one bullet line: severity + actionable directive. */
function violationsMarkdownText(violations: AestheticViolation[]): string {
    let text = ""
    for (let i = 0; i < violations.length; i++) {
        const v = violations[i]
        const action = v.directive.length > 0 ? v.directive : `${v.rule}: ${v.expected}`
        text += `• ${severityName(v.severity)} — ${action}\n`
    }
    return text
}

/** Spectral prototypes over the captured frame + boxes; undefined when inputs are missing. */
function computeSpectral(input: CascadeInput): SpectralScore | undefined {
    const frame = input.frame
    const boxes = input.boxes
    if (frame === undefined || boxes === undefined || boxes.length < 2) {
        return undefined
    }
    const graph = graphSpectrum(boxes)
    const level1 = waveletProfile(frame).levelAt(1)
    return new SpectralScore(
        graph.algebraicConnectivity,
        graph.spectrumExponent,
        level1 !== undefined ? level1.concentration : -1.0)
}
