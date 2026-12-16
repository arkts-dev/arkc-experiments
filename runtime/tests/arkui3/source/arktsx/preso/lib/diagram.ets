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
import { Easing, EasingCurve, memoize, remember, rememberAnimatedState, rememberMutableState, RunEffect, timeAnimation } from "arkui.incremental.runtime"
import { Canvas, FontCollection, RoundedRectangle } from "arktsx.graphics"
import { CanvasCore, Column, Container, indents, lerpRGB, SizePolicy } from "arktsx.ui"
import {
    defaultLayoutOptions,
    defaultTheme,
    DiagramAnimationOptions,
    DiagramTheme,
    drawDiagram,
    interpolateDiagrams,
    layoutDiagram,
    makeFontCollection,
    ParagraphTextMeasurer,
    parseMermaid,
    PositionedDiagram,
    resolveRevealTiming,
    revealDiagram,
    revealTotalMs,
    RevealTiming,
    SceneTransitionOptions,
} from "arktsx.diagram"
import { SlideHeader } from "./slides"
import { currentSlideTheme, SlideTheme } from "./theme"
import { requirePresoCursor } from "./fragment"

// Surfaced so a deck can draw an arbitrary graph and animate a change through
// it, without reaching into the diagram package directly.
export { AnimatedGraph, Direction, GraphLink, GraphNode } from "arktsx.diagram"
export type { AnimatedGraphOptions } from "arktsx.diagram"

// scale must be a positive multiplier; anything else falls back to 1 (fit).
function resolveScale(scale?: float): float {
    // @SuppressWarnings("redundant-non-null-assertion")
    return scale !== undefined && scale > 0 ? scale! : 1
}

// Reveal state held across memo re-evaluations (same discipline as
// arktsx.diagram's DiagramImpl): timing resolved once, the animation-clock
// stamp of the first frame, and the layout the wave applies to.
class FigureRevealClock {
    readonly timing: RevealTiming
    startedAt: long = -1
    target: PositionedDiagram | undefined = undefined

    constructor(timing: RevealTiming) {
        this.timing = timing
    }
}

// One in-flight morph between scenes: layouts captured at the step change,
// plus the clock stamp of the first frame (stamped lazily on first read).
class FigureMorph {
    readonly from: PositionedDiagram
    readonly to: PositionedDiagram
    readonly duration: int
    readonly easing: EasingCurve
    startedAt: long = -1

    constructor(from: PositionedDiagram, to: PositionedDiagram, duration: int, easing: EasingCurve) {
        this.from = from
        this.to = to
        this.duration = duration
        this.easing = easing
    }
}

class FigureLayoutTracker {
    current: PositionedDiagram | undefined = undefined
}

/**
 * Renders a Mermaid source scaled to fit whatever region the slide author
 * places it in. Slides call it inside a sized Container (or a Column row); the
 * diagram fills the region letterboxed, and re-parses only when `source`
 * changes. `theme` overrides the default lavender/white theme; `scale` zooms
 * the fit-to-region (1 = fit). Pass `animation` to play a staggered build-up
 * (nodes pop in, then edges wipe on) when the figure mounts.
 */
@memo
export function DiagramFigure(source: string, theme?: DiagramTheme, scale?: float, animation?: DiagramAnimationOptions): void {
    const fontCollection = remember((): FontCollection => makeFontCollection())
    const measurer = remember(() => new ParagraphTextMeasurer(fontCollection))
    // Same font-true measurement as Diagram; figures zoom rather than wrap.
    const figureOptions = defaultLayoutOptions()
    figureOptions.fontSize = (theme ?? defaultTheme()).fontSize
    const positioned = memoize(() => layoutDiagram(parseMermaid(source), measurer, figureOptions))
    const resolvedScale = resolveScale(scale)
    if (animation === undefined) {
        CanvasCore({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }, (canvas: Canvas, rect: RoundedRectangle): void => {
            try {
                // @SuppressWarnings("redundant-non-null-assertion")
                drawDiagram(canvas, rect, positioned, theme !== undefined ? theme! : defaultTheme(), fontCollection, resolvedScale)
            } catch (e) {
                // A draw exception escaping into the ANI callback would turn into a
                // fatal runtime error; log it and leave the region blank instead.
                console.log(`[preso] diagram draw failed: ${e}`)
            }
        })
        return
    }
    // @SuppressWarnings("redundant-non-null-assertion")
    const loop = animation!.loop === true
    // @SuppressWarnings("redundant-non-null-assertion")
    const holdMs = (animation!.holdMs ?? 1500).toDouble()
    // @SuppressWarnings("redundant-non-null-assertion")
    const revealClock = remember((): FigureRevealClock => new FigureRevealClock(resolveRevealTiming(animation!)))
    revealClock.target = positioned
    // The clock is the runtime's `timeAnimation` (a custom generic
    // TimeAnimation class crashes the OHOS AOT compiler). Returning a constant
    // once the wave finished stops the per-frame redraws.
    const clock = rememberAnimatedState<double>(() => timeAnimation<double>((elapsed: long): double => {
        const reveal = revealClock
        if (reveal.startedAt < 0) {
            reveal.startedAt = elapsed
            return 0.0
        }
        const elapsedSince = (elapsed - reveal.startedAt).toDouble()
        const target = reveal.target
        if (target === undefined) return elapsedSince
        // @SuppressWarnings("redundant-non-null-assertion")
        const total = revealTotalMs(target!, reveal.timing)
        if (loop) {
            // A looping figure never settles: the clock wraps after the reveal
            // plus a hold, so the build-up repeats for as long as the slide is
            // up. The modulo is what keeps it bounded — an unwrapped elapsed
            // time grows forever, and each frame would re-walk every past
            // reveal to derive the same progress.
            const cycle = total + holdMs
            // Phase-shifted by a whole reveal, so the cycle OPENS on the
            // finished figure and holds there before rebuilding. That ordering
            // is what keeps the still exports honest: they capture a few
            // hundred milliseconds after a slide appears, and an unshifted loop
            // would catch the figure mid-wipe — a half-drawn tree in the PDF.
            const shifted = elapsedSince + total
            return shifted - Math.floor(shifted / cycle) * cycle
        }
        if (elapsedSince >= total) return total
        return elapsedSince
    }), true)
    CanvasCore({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }, (canvas: Canvas, rect: RoundedRectangle): void => {
        try {
            const reveal = revealDiagram(positioned, clock.value, revealClock.timing)
            // @SuppressWarnings("redundant-non-null-assertion")
            drawDiagram(canvas, rect, positioned, theme !== undefined ? theme! : defaultTheme(), fontCollection, resolvedScale, reveal.progress)
        } catch (e) {
            // A draw exception escaping into the ANI callback would turn into a
            // fatal runtime error; log it and leave the region blank instead.
            console.log(`[preso] diagram draw failed: ${e}`)
        }
    })
}

/**
 * Projects the active slide theme onto the diagram module's [DiagramTheme], so
 * a mermaid diagram inherits the deck's colors. The background stays
 * transparent — the slide (or an enclosing [Card]) already paints its own.
 *
 * Note: the diagram renderer keeps a fixed pastel fill for the non-rectangle
 * shapes (diamond, stadium, cylinder, …) that is not themeable; rectangles and
 * edges follow this theme.
 */
export function diagramTheme(theme: SlideTheme): DiagramTheme {
    return {
        background: 0,
        // Boxes must read as filled panels against the page: the flat palettes
        // (e.g. Huawei light) set surface == background, so derive the fill
        // from the page toward the border hue — a faint wash on light palettes,
        // a lift on dark ones, both theme-derived rather than hardcoded.
        nodeFill: lerpRGB(0.2, theme.background, theme.surfaceBorder).value,
        nodeStroke: theme.surfaceBorder.value,
        edgeColor: theme.textSecondary.value,
        textColor: theme.textPrimary.value,
        // Icons read as emphasis, same as 【…】 keywords — accent by default,
        // overridable per node by the `icon … #hex` directive.
        iconColor: theme.accent.value,
        // Slightly above caption size: large enough to read, small enough that
        // many nodes and edge labels fit without crowding.
        fontSize: Math.max(theme.captionSize.toFloat() * 1.2f, 20.0f).toFloat(),
        // Above half the node font: edge labels are annotations the reader
        // must actually read (coverage counts, severities, timings), not
        // decorative fine print — 0.4x left them ~9px on screen.
        edgeLabelScale: 0.75f,
        strokeWidth: 2.5f,
    }
}

/**
 * A mermaid diagram fit to the available space: [arktsx.diagram] parses, lays
 * out and draws the source, and the diagram is scaled + centered into the
 * parent (aspect ratio preserved). Needs a stretched-height parent — use it
 * inside a [SlideFrame] body, a [SplitSlide] panel, or a full [DiagramSlide].
 * Pass `animation` to play a staggered build-up when the diagram mounts.
 */
@memo
export function Diagram(source: string, theme?: DiagramTheme, animation?: DiagramAnimationOptions): void {
    const fontCollection = remember(() => makeFontCollection())
    const measurer = remember(() => new ParagraphTextMeasurer(fontCollection))
    // `theme` (or the ambient slide theme) is read in the body so a theme
    // change re-projects colors; layout is memoized so a theme-only change
    // does not re-measure every label.
    const resolved = theme ?? diagramTheme(currentSlideTheme())
    // Measure at the font the labels are DRAWN with — the layout default (14)
    // undersizes every box against a themed draw font, so text spills. The
    // aspect aims strip wrapping at a slide body (wide, not tall).
    const layoutOptions = defaultLayoutOptions()
    layoutOptions.fontSize = resolved.fontSize
    layoutOptions.targetAspect = 2.2f
    const positioned = memoize(() => layoutDiagram(parseMermaid(source), measurer, layoutOptions))
    if (animation === undefined) {
        CanvasCore({
            widthSpec: "100%",
            heightSpec: "100%",
        }, (canvas: Canvas, rect: RoundedRectangle): void => {
            try {
                drawDiagram(canvas, rect, positioned, resolved, fontCollection)
            } catch (e) {
                // A JS exception escaping into the ANI draw callback is fatal.
                console.log(`[preso] diagram draw failed: ${e}`)
            }
        })
        return
    }
    // @SuppressWarnings("redundant-non-null-assertion")
    const loop = animation!.loop === true
    // @SuppressWarnings("redundant-non-null-assertion")
    const holdMs = (animation!.holdMs ?? 1500).toDouble()
    // @SuppressWarnings("redundant-non-null-assertion")
    const revealClock = remember((): FigureRevealClock => new FigureRevealClock(resolveRevealTiming(animation!)))
    revealClock.target = positioned
    const clock = rememberAnimatedState<double>(() => timeAnimation<double>((elapsed: long): double => {
        const reveal = revealClock
        if (reveal.startedAt < 0) {
            reveal.startedAt = elapsed
            return 0.0
        }
        const elapsedSince = (elapsed - reveal.startedAt).toDouble()
        const target = reveal.target
        if (target === undefined) return elapsedSince
        // @SuppressWarnings("redundant-non-null-assertion")
        const total = revealTotalMs(target!, reveal.timing)
        if (loop) {
            // A looping figure never settles: the clock wraps after the reveal
            // plus a hold, so the build-up repeats for as long as the slide is
            // up. The modulo is what keeps it bounded — an unwrapped elapsed
            // time grows forever, and each frame would re-walk every past
            // reveal to derive the same progress.
            const cycle = total + holdMs
            // Phase-shifted by a whole reveal, so the cycle OPENS on the
            // finished figure and holds there before rebuilding. That ordering
            // is what keeps the still exports honest: they capture a few
            // hundred milliseconds after a slide appears, and an unshifted loop
            // would catch the figure mid-wipe — a half-drawn tree in the PDF.
            const shifted = elapsedSince + total
            return shifted - Math.floor(shifted / cycle) * cycle
        }
        if (elapsedSince >= total) return total
        return elapsedSince
    }), true)
    CanvasCore({
        widthSpec: "100%",
        heightSpec: "100%",
    }, (canvas: Canvas, rect: RoundedRectangle): void => {
        try {
            const reveal = revealDiagram(positioned, clock.value, revealClock.timing)
            drawDiagram(canvas, rect, positioned, resolved, fontCollection, undefined, reveal.progress)
        } catch (e) {
            // A JS exception escaping into the ANI draw callback is fatal.
            console.log(`[preso] diagram draw failed: ${e}`)
        }
    })
}

/**
 * A sequence of Mermaid scenes as one morphing figure, stepped by the deck
 * player's cursor: fragment `atFragment + i` shows scene `i`, so the slide's
 * Next button (and live video export) advance the diagram — matched node ids
 * slide to their new geometry, new nodes pop in, removed nodes shrink out.
 * Declare the stepping in the slide's `fragmentCount` (scenes − 1 when the
 * figure owns the whole slide's fragments). Scenes share the figure treatment:
 * no wrapping, letterboxed fit, `scale` zooms the fit. Requires a [DeckPlayer]
 * scope ([requirePresoCursor]).
 */
@memo
export function DiagramScenesFigure(
    sources: string[],
    atFragment: int = 0,
    theme?: DiagramTheme,
    scale?: float,
    transition?: SceneTransitionOptions
): void {
    const fontCollection = remember((): FontCollection => makeFontCollection())
    const measurer = remember(() => new ParagraphTextMeasurer(fontCollection))
    const figureOptions = defaultLayoutOptions()
    figureOptions.fontSize = (theme ?? defaultTheme()).fontSize
    const resolvedScale = resolveScale(scale)
    let duration: int = 500
    let easing: EasingCurve = Easing.EaseInOut
    if (transition !== undefined) {
        // @SuppressWarnings("redundant-non-null-assertion")
        if (transition!.duration !== undefined) duration = transition!.duration!
        // @SuppressWarnings("redundant-non-null-assertion")
        if (transition!.easing !== undefined) easing = transition!.easing!
    }
    // Reading `sources` inside memoize: a sources change re-lays-out every
    // scene; the cursor is read inside the RunEffect expression, which tracks
    // it reactively there.
    const scenes = memoize((): PositionedDiagram[] => {
        const laidOut: PositionedDiagram[] = []
        for (let i = 0; i < sources.length; i++) {
            laidOut.push(layoutDiagram(parseMermaid(sources[i]), measurer, figureOptions))
        }
        return laidOut
    })
    const cursor = requirePresoCursor()

    const morphState = rememberMutableState<FigureMorph | undefined>(undefined)
    const tracker = remember((): FigureLayoutTracker => new FigureLayoutTracker())
    // Transition capture MUST live in RunEffect: its listener runs via
    // scheduleCallback after the call-tree pass, the only place a state write
    // is allowed. Writing morphState from the memo body crashes with
    // "prohibited to modify a state when updating a call tree".
    RunEffect(
        scenes[Math.max(0, Math.min(cursor.value.fragment - atFragment, scenes.length - 1)).toInt()],
        (next: PositionedDiagram): void => {
            const previous = tracker.current
            tracker.current = next
            if (previous === undefined || previous === next) {
                // Identity morph: routes `next` through the same draw path and
                // finishes immediately, so the canvas never idles blank.
                morphState.value = new FigureMorph(next, next, 1, easing)
                return
            }
            // @SuppressWarnings("redundant-non-null-assertion")
            morphState.value = new FigureMorph(previous!, next, duration, easing)
        })

    // Same clock discipline as the reveal: eased blend 0..1, constant outside
    // a transition, so an idle figure costs no per-frame redraw.
    const clock = rememberAnimatedState<double>(() => timeAnimation<double>((elapsed: long): double => {
        const active = morphState.value
        if (active === undefined) return 1.0
        if (active.startedAt < 0) {
            active.startedAt = elapsed
            return 0.0
        }
        const raw = (elapsed - active.startedAt).toDouble() / active.duration.toDouble()
        if (raw <= 0.0) return 0.0
        if (raw >= 1.0) return 1.0
        return active.easing(raw)
    }), true)

    CanvasCore({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }, (canvas: Canvas, rect: RoundedRectangle): void => {
        try {
            const active = morphState.value
            if (active === undefined) return
            const blend = clock.value
            if (blend < 1.0) {
                const interp = interpolateDiagrams(active.from, active.to, blend)
                // @SuppressWarnings("redundant-non-null-assertion")
                drawDiagram(canvas, rect, interp.positioned, theme !== undefined ? theme! : defaultTheme(), fontCollection, resolvedScale, interp.progress)
            } else {
                // @SuppressWarnings("redundant-non-null-assertion")
                drawDiagram(canvas, rect, active.to, theme !== undefined ? theme! : defaultTheme(), fontCollection, resolvedScale)
            }
        } catch (e) {
            // A draw exception escaping into the ANI callback would turn into a
            // fatal runtime error; log it and leave the region blank instead.
            console.log(`[preso] diagram draw failed: ${e}`)
        }
    })
}

/** Full-slide diagram: themed background + optional header, then [Diagram] fills the rest. */
@memo
export function DiagramSlide(
    title: string,
    source: string,
    kicker: string = "",
    subtitle: string = "",
): void {
    const theme = currentSlideTheme()
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        backgroundColor: theme.background,
        padding: indents(theme.gutter),
    }) {
        Column({
            contentGap: theme.gap * 2,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            SlideHeader(title, kicker, subtitle)
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }) {
                Diagram(source)
            }
        }
    }
}
