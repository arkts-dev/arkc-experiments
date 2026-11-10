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
    MutableState,
    rememberAnimatedState,
    rememberDisposable,
    rememberMutableState,
    RunEffect,
    timeAnimation,
} from 'arkui.incremental.runtime'
import { Canvas, RoundedRectangle, Data } from 'arktsx.graphics'
import { ImageStyle, ImageFit } from './image'
import { CanvasCore, CustomDraw } from './canvas'
import { resolvedSvgString } from './svgImage'
import { AnimatedSvgPainter } from '../graphics/svg'
import { AmbientThemeState } from '../theme/theme'
import { substituteSvgRoleColors } from '../theme/svgRoleColors'
import { DataLoader } from '../utils/loader'
import { SizePolicy } from '../layout/policy'
import { clamp } from '../utils'

/**
 * The painter's root fit, from the style's [ImageFit]: `cover` scales the
 * picture so it covers the box — the largest dimension fits — and everything
 * else letterboxes. `undefined` leaves the SVG's own `preserveAspectRatio` to
 * decide, which is what an SVG in ordinary content wants.
 */
function sliceFromFit(style: ImageStyle | undefined): boolean | undefined {
    if (style?.imageFit === ImageFit.Cover) return true
    if (style?.imageFit === ImageFit.Contain || style?.imageFit === ImageFit.ScaleDown) return false
    return undefined
}

/**
 * Adds a node that renders an SVG with CSS `@keyframes` animation.
 *
 * The SVG is re-parsed whenever `svgContent` changes (the A2UI integration feeds
 * it a `DynamicString`); the reactive frame clock drives per-frame redraws
 * through {@link CanvasCore}'s controlled scope. When the SVG has no animation
 * (or every animation has finished and is not repeating), the clock freezes and
 * redraws stop.
 *
 * `progress` is an optional caller-owned playhead, normalized to `0..1` over the
 * document's own timeline (`AnimatedSvgPainter.maxEnd`). With it the figure can
 * be scrubbed: the painter draws at `progress * maxEnd` instead of at the clock.
 * The clock still runs, and publishes its position into `progress` on every
 * frame — so a control bound to that state (a slider thumb) rides along with the
 * initial play for free. A value the clock did not write is taken as a finger on
 * that control: from then on the caller owns the timeline and the clock leaves it
 * alone.
 */
@memo
export function AnimatedSVG(
    svgContent: string,
    style?: ImageStyle,
    @memo
    content?: () => void,
    progress?: MutableState<number>
): void {
    const asked: ImageStyle | undefined = style
    const painterState = rememberMutableState<AnimatedSvgPainter | undefined>(undefined)
    // Re-parse when the content or the theme changes; close the previous painter.
    // Symbolic `var(--role)` colours are resolved against the ambient theme first.
    RunEffect(substituteSvgRoleColors(svgContent, AmbientThemeState()?.value?.colors), (value: string) => {
        painterState.value?.close()
        painterState.value = new AnimatedSvgPainter(value, sliceFromFit(asked))
    })
    // Close the current painter on unmount.
    rememberDisposable(() => undefined, () => { painterState.value?.close() })

    // The clock is the runtime's own `timeAnimation` (not a custom TimeAnimation
    // implementation — the OHOS AOT compiler crashes on a framework-level class
    // that implements the generic `TimeAnimation<Value>`). It reads the painter's
    // animation properties lazily so it stays correct even though the painter is
    // rebuilt asynchronously via RunEffect, and freezes (returns a constant) once
    // every finite animation finishes.
    const clock = rememberAnimatedState<double>(() => timeAnimation((elapsed: long): double => {
        const painter = painterState.value
        if (painter === undefined || !painter.hasAnimation) return 0
        const end = painter.maxEnd
        if (!painter.infinite && elapsed.toFloat() >= end) return end.toDouble()
        return elapsed.toDouble()
    }, 0), true)

    // The playhead the clock last published, and whether a finger has since taken
    // the timeline over. `RunEffect` delivers on the UI thread's callback queue,
    // so writing `progress` here never lands inside a draw.
    const published = rememberMutableState<number>(-1.0)
    const takenOver = rememberMutableState<boolean>(false)
    // A memo parameter never narrows, so the playhead gets a non-optional alias;
    // `scrub` is what actually decides whether it is honoured, and both are only
    // touched together, so the alias is never dereferenced when it is absent.
    const playhead: MutableState<number> = progress!
    const scrub = progress !== undefined

    RunEffect(clock.value, (elapsed: double): void => {
        const painter = painterState.value
        if (!scrub || painter === undefined || takenOver.value) return
        const end = painter.maxEnd
        if (end <= 0) return
        if (published.value >= 0.0 && playhead.value !== published.value) {
            takenOver.value = true
            return
        }
        const next = clamp(elapsed / end.toDouble(), 0.0, 1.0)
        published.value = next
        playhead.value = next
    })

    const onDraw: CustomDraw = (canvas: Canvas, rect: RoundedRectangle): void => {
        const painter = painterState.value
        if (painter === undefined) return
        if (scrub) {
            painter.draw(canvas, rect, (clamp(playhead.value, 0.0, 1.0) * painter.maxEnd.toDouble()).toFloat())
        } else {
            painter.draw(canvas, rect, clock.value.toFloat())
        }
    }

    // A caller that asks for a size policy means it — a picture in a grid cell
    // is told how big it is and must fill that box. Only when it asks for
    // nothing does the picture fall back to the size written in its markup,
    // which is what an SVG in ordinary flowing content wants.
    const canvasStyle: ImageStyle = { clippable: true }
    // `Wrapped` counts as asking for nothing: a canvas is a leaf with no content
    // to wrap, so a wrapped canvas measures its padding — zero — and the figure
    // disappears inside a correctly sized box.
    if (asked !== undefined) {
        if (asked.width !== undefined) canvasStyle.width = asked.width
        if (asked.height !== undefined) canvasStyle.height = asked.height
        if (asked.widthPolicy !== undefined && asked.widthPolicy !== SizePolicy.Wrapped) canvasStyle.widthPolicy = asked.widthPolicy
        if (asked.heightPolicy !== undefined && asked.heightPolicy !== SizePolicy.Wrapped) canvasStyle.heightPolicy = asked.heightPolicy
    }
    if (canvasStyle.width === undefined && canvasStyle.widthPolicy === undefined) {
        canvasStyle.width = (painterState.value?.intrinsicWidth ?? 0).toDouble()
    }
    if (canvasStyle.height === undefined && canvasStyle.heightPolicy === undefined) {
        canvasStyle.height = (painterState.value?.intrinsicHeight ?? 0).toDouble()
    }
    CanvasCore(canvasStyle, onDraw, content)
}

// The animated counterpart of SVGImageFromUrl: fetches the bytes once (guarded
// against a stale url), resolves the `var(--role)` vocabulary against the
// ambient theme, then renders the same frame clock as [AnimatedSVG].
@memo
export function AnimatedSVGFromUrl(
    url: string,
    style?: ImageStyle,
    @memo
    content?: () => void
): void {
    const asked: ImageStyle | undefined = style
    const painterState = rememberMutableState<AnimatedSvgPainter | undefined>(undefined)
    const generation = rememberMutableState<number>(0)
    // Read the theme once so the async loader has the colours to substitute.
    const colors = AmbientThemeState()?.value?.colors
    RunEffect(url, (url: string): void => {
        const gen = ++generation.value
        DataLoader.load(url).then((data: Data): void => {
            if (gen !== generation.value) return
            const svg = resolvedSvgString(data, colors)
            painterState.value?.close()
            painterState.value = svg.length > 0
                ? new AnimatedSvgPainter(svg, sliceFromFit(asked))
                : undefined
        }).catch((err: Error): void => {
            if (gen !== generation.value) return
            // Strip query params to avoid leaking access tokens in logs.
            const safeUrl = url.indexOf('?') >= 0 ? url.substring(0, url.indexOf('?')) : url
            console.error(`[AnimatedSVG] Failed to load SVG from ${safeUrl}: ${err}`)
            painterState.value?.close()
            painterState.value = undefined
        })
    })
    // Close the painter and invalidate an in-flight load so its late resolve
    // can't touch a dead node.
    rememberDisposable(() => undefined, () => {
        generation.value = generation.value + 1
        painterState.value?.close()
    })

    // The same clock as [AnimatedSVG]: the runtime's own `timeAnimation`, reading
    // the painter's animation properties lazily so it stays correct even though
    // the painter is rebuilt asynchronously via RunEffect.
    const clock = rememberAnimatedState<double>(() => timeAnimation((elapsed: long): double => {
        const painter = painterState.value
        if (painter === undefined || !painter.hasAnimation) return 0
        const end = painter.maxEnd
        if (!painter.infinite && elapsed.toFloat() >= end) return end.toDouble()
        return elapsed.toDouble()
    }, 0), true)

    const onDraw: CustomDraw = (canvas: Canvas, rect: RoundedRectangle): void => {
        const painter = painterState.value
        if (painter !== undefined) painter.draw(canvas, rect, clock.value.toFloat())
    }

    // A caller that asks for a size policy means it — a picture in a grid cell
    // is told how big it is and must fill that box.
    const canvasStyle: ImageStyle = { clippable: true }
    // `Wrapped` counts as asking for nothing: a canvas is a leaf with no content
    // to wrap, so a wrapped canvas measures its padding — zero — and the figure
    // disappears inside a correctly sized box.
    if (asked !== undefined) {
        if (asked.width !== undefined) canvasStyle.width = asked.width
        if (asked.height !== undefined) canvasStyle.height = asked.height
        if (asked.widthPolicy !== undefined && asked.widthPolicy !== SizePolicy.Wrapped) canvasStyle.widthPolicy = asked.widthPolicy
        if (asked.heightPolicy !== undefined && asked.heightPolicy !== SizePolicy.Wrapped) canvasStyle.heightPolicy = asked.heightPolicy
    }
    if (canvasStyle.width === undefined && canvasStyle.widthPolicy === undefined) {
        canvasStyle.width = (painterState.value?.intrinsicWidth ?? 0).toDouble()
    }
    if (canvasStyle.height === undefined && canvasStyle.heightPolicy === undefined) {
        canvasStyle.height = (painterState.value?.intrinsicHeight ?? 0).toDouble()
    }
    CanvasCore(canvasStyle, onDraw, content)
}
