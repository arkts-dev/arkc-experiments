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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    Easing,
    EasingCurve,
    memoize,
    remember,
    rememberAnimatedState,
    rememberMutableState,
    RunEffect,
    timeAnimation,
    MutableState,
} from 'arkui.incremental.runtime'
import { Canvas, FontCollection, RoundedRectangle } from 'arktsx.graphics'
import { CanvasCore } from 'arktsx.ui'
import { parseMermaid } from './mermaid/parse'
import { layoutDiagram, PositionedDiagram } from './layout/layout'
import { makeFontCollection, ParagraphTextMeasurer } from './layout/measure'
import { defaultTheme, DiagramTheme, drawDiagram } from './render/draw'
import { interpolateDiagrams } from './animation/interpolate'

/** Timing of the morph between two consecutive scenes. */
export interface SceneTransitionOptions {
    /** Transition duration in milliseconds (default 400). */
    // @SuppressWarnings("optional-interface-property")
    duration?: int
    /** Blend easing (default `Easing.EaseInOut`). */
    // @SuppressWarnings("optional-interface-property")
    easing?: EasingCurve
}

// One in-flight morph: the layout captured when the step changed (`from`),
// the layout being moved to (`to`), and the animation-clock stamp of the first
// frame. `startedAt < 0` means "stamp on the next clock read".
class MorphTransition {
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

// Remembers the layout the component last showed, so a step (or source)
// change can diff against it. Held in `remember` — a plain object with no
// state of its own to the runtime.
class LayoutTracker {
    current: PositionedDiagram | undefined = undefined
}

/**
 * Render a sequence of Mermaid scenes with an animated morph between
 * consecutive ones. Nodes matched by id slide/grow to their new geometry,
 * nodes only in the target scene pop in, nodes that disappear shrink out;
 * edges re-route, enter as a wipe from their source, and exit as a reverse
 * wipe — the D2 "scenes share a subject" model, with caller-owned stepping:
 * advance `step` (clamped to the scene range) from a button, a timer state,
 * or a test.
 */
@memo
export function AnimatedDiagram(
    step: MutableState<int>,
    sources: string[],
    theme?: DiagramTheme,
    scale?: float,
    transition?: SceneTransitionOptions
): void {
    // @SuppressWarnings("redundant-non-null-assertion")
    const resolvedTheme = theme !== undefined ? theme! : defaultTheme()
    // Nested ifs, not && chains: the memo plugin rewrites parameters to unions
    // and a `> 0` read in the second conjunct loses narrowing.
    let resolvedScale: float = 1f
    if (scale !== undefined) {
        // @SuppressWarnings("redundant-non-null-assertion")
        if (scale! > 0) resolvedScale = scale!
    }
    let duration: int = 400
    let easing: EasingCurve = Easing.EaseInOut
    if (transition !== undefined) {
        // @SuppressWarnings("redundant-non-null-assertion")
        if (transition!.duration !== undefined) duration = transition!.duration!
        // @SuppressWarnings("redundant-non-null-assertion")
        if (transition!.easing !== undefined) easing = transition!.easing!
    }
    const fontCollection = remember((): FontCollection => makeFontCollection())
    const measurer = remember(() => new ParagraphTextMeasurer(fontCollection))
    // Reading `sources` inside memoize: a sources change re-lays-out every
    // scene; reading `step.value` below subscribes this scope to step moves.
    const scenes = memoize((): PositionedDiagram[] => {
        const laidOut: PositionedDiagram[] = []
        for (let i = 0; i < sources.length; i++) {
            laidOut.push(layoutDiagram(parseMermaid(sources[i]), measurer))
        }
        return laidOut
    })
    const clampedStep = Math.max(0, Math.min(step.value, scenes.length - 1)).toInt()
    const current = scenes[clampedStep]

    const transitionState = rememberMutableState<MorphTransition | undefined>(undefined)
    const tracker = remember((): LayoutTracker => new LayoutTracker())
    // Transition capture MUST live in RunEffect: its listener runs via
    // scheduleCallback after the call-tree pass, the only place a state write
    // is allowed. Writing transitionState from the memo body crashes with
    // "prohibited to modify a state when updating a call tree".
    RunEffect(
        current,
        (next: PositionedDiagram): void => {
            const previous = tracker.current
            tracker.current = next
            if (previous === undefined || previous === next) {
                // Identity morph: routes `next` through the same draw path and
                // finishes immediately, so the canvas never idles blank.
                transitionState.value = new MorphTransition(next, next, 1, easing)
                return
            }
            // @SuppressWarnings("redundant-non-null-assertion")
            transitionState.value = new MorphTransition(previous!, next, duration, easing)
        })

    // Same clock discipline as the reveal in diagram.ets: the runtime's
    // `timeAnimation` (a custom generic TimeAnimation class crashes the OHOS
    // AOT compiler), returning the eased blend 0..1 and going constant outside
    // a transition so idle diagrams cost no per-frame redraw.
    const clock = rememberAnimatedState<double>(() => timeAnimation<double>((elapsed: long): double => {
        const active = transitionState.value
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
        widthSpec: (current.width * resolvedScale).toInt().toString(),
        heightSpec: (current.height * resolvedScale).toInt().toString(),
    }, (canvas: Canvas, rect: RoundedRectangle): void => {
        try {
            const active = transitionState.value
            if (active === undefined) {
                drawDiagram(canvas, rect, current, resolvedTheme, fontCollection)
                return
            }
            const blend = clock.value
            if (blend < 1.0) {
                const interp = interpolateDiagrams(active.from, active.to, blend)
                drawDiagram(canvas, rect, interp.positioned, resolvedTheme, fontCollection, undefined, interp.progress)
            } else {
                drawDiagram(canvas, rect, active.to, resolvedTheme, fontCollection)
            }
        } catch (e) {
            // A JS exception escaping into the ANI draw callback turns into
            // "FATAL: ANI function failed (status: 3)" — log it instead.
            console.log(`[diagram] scene draw failed: ${e}`)
        }
    })
}
