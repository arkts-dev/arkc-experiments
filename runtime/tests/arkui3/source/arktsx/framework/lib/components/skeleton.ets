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
    AnimatedState,
    periodicAnimation,
    rememberAnimatedState,
} from 'arkui.incremental.runtime'
import { Canvas, RoundedRectangle, Paint } from 'arktsx.graphics'
import { CanvasCore, CustomDraw } from './canvas'
import { Color } from '../graphics/color'
import { LinearGradient } from '../graphics/gradients'
import { Style } from './style'
import { SizePolicy } from '../layout/policy'
import { roundedCorners } from '../graphics/corners'

/**
 * Style for the shimmer overlay pattern, extends Style.
 */
export interface ShimmerStyle extends Style {
    /** Color of the shimmer highlight travelling across the placeholder */
    // @SuppressWarnings("optional-interface-property")
    shimmerColor?: Color
}

/**
 * Style for the Skeleton loading placeholder component, extends Style.
 */
export interface SkeletonStyle extends ShimmerStyle {
    /** Number of text lines to simulate (default 3) */
    // @SuppressWarnings("optional-interface-property")
    lines?: int
    /** Height of each line in pixels (default 14) */
    // @SuppressWarnings("optional-interface-property")
    lineHeight?: int
    /** Gap between lines in pixels (default 8) */
    // @SuppressWarnings("optional-interface-property")
    lineSpacing?: int
    /** Percentage width of the last line (default 60, for realistic text) */
    // @SuppressWarnings("optional-interface-property")
    lastLineWidth?: number
    /** Show a circular avatar placeholder */
    // @SuppressWarnings("optional-interface-property")
    avatar?: boolean
    /** Avatar size in pixels (default 40) */
    // @SuppressWarnings("optional-interface-property")
    avatarSize?: int
    /** Rectangular block placeholder */
    // @SuppressWarnings("optional-interface-property")
    card?: boolean
    /** Card height in pixels (default 120) */
    // @SuppressWarnings("optional-interface-property")
    cardHeight?: int
    /** Enable shimmer animation (default true) */
    // @SuppressWarnings("optional-interface-property")
    animated?: boolean
}

// ---------------------------------------------------------------------------
// Constants
// ---------------------------------------------------------------------------

const LINE_CORNER_RADIUS: int = 4
const CARD_CORNER_RADIUS: int = 8
const SKELETON_PAD: int = 12
const AVATAR_LINE_GAP: int = 14
const SHIMMER_GAP_RATIO: number = 0.5
const SHIMMER_PERIOD_FRAMES: int = 90

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/**
 * Base gray colour used for the placeholder fill.
 */
function baseFillColor(): Color {
    return Color.rgb(230, 230, 235)
}

/**
 * Draw the skeleton shapes (lines / avatar / card) into the canvas clipped to
 * the given bounding rectangle, using the supplied paint.
 */
function drawSkeletonShapes(
    canvas: Canvas,
    rect: RoundedRectangle,
    paint: Paint,
    style: SkeletonStyle,
): void {
    const lines = style.lines ?? 3
    const lineH = style.lineHeight ?? 14
    const lineGap = style.lineSpacing ?? 8
    const lastW = (style.lastLineWidth ?? 60) / 100.0
    const avatar = style.avatar ?? false
    const avatarSize = (style.avatarSize ?? 40).toFloat()
    const card = style.card ?? false
    const cardH = (style.cardHeight ?? 120).toFloat()

    const left = rect.left
    const top = rect.top
    const w = rect.width

    const padF = SKELETON_PAD.toFloat()
    const avatarGapF = AVATAR_LINE_GAP.toFloat()
    const lineHf = lineH.toFloat()
    const lineGapF = lineGap.toFloat()
    const lineCrnr = LINE_CORNER_RADIUS.toFloat()
    const cardCrnr = CARD_CORNER_RADIUS.toFloat()
    const twoPadF = (2.0 * SKELETON_PAD).toFloat()
    const cardHf = cardH

    if (card) {
        const radii = new ValueArray<float>(1)
        radii[0] = cardCrnr
        const r = RoundedRectangle.makeXYWH(
            left + padF, top + padF,
            (w - twoPadF).toFloat(), cardHf,
            radii,
        )
        canvas.drawRRect(r, paint)
        return
    }

    // -- Line(s) mode -------------------------------------------------------
    const halfSize = (avatarSize / 2.0).toFloat()
    if (avatar) {
        canvas.drawCircle((left + padF + halfSize).toFloat(), (top + padF + halfSize).toFloat(), halfSize, paint)

        const lineL = left + padF + avatarSize + avatarGapF
        const lineW = (w - SKELETON_PAD.toFloat() - lineL + left).toFloat()

        let y = top + padF
        const radii = new ValueArray<float>(1)
        radii[0] = lineCrnr
        for (let i = 0; i < lines; i++) {
            const lw = (i === lines - 1) ? (lineW * lastW).toFloat() : lineW
            const lx = (i === lines - 1) ? (lineL + lineW - lw).toFloat() : lineL
            const r = RoundedRectangle.makeXYWH(lx.toFloat(), y.toFloat(), lw.toFloat(), lineHf, radii)
            canvas.drawRRect(r, paint)
            y += lineHf + lineGapF
        }
    } else {
        const lineL = left + padF
        const lineW = (w - twoPadF).toFloat()

        let y = top + padF
        const radii = new ValueArray<float>(1)
        radii[0] = lineCrnr
        for (let i = 0; i < lines; i++) {
            const lw = (i === lines - 1) ? (lineW * lastW).toFloat() : lineW
            const lx = (i === lines - 1) ? (lineL + lineW - lw).toFloat() : lineL
            const r = RoundedRectangle.makeXYWH(lx.toFloat(), y.toFloat(), lw.toFloat(), lineHf, radii)
            canvas.drawRRect(r, paint)
            y += lineHf + lineGapF
        }
    }
}

// ---------------------------------------------------------------------------
// ShimmerPattern -- a single shimmering rectangle for embedding in custom
// loading states of other components.
// ---------------------------------------------------------------------------

/**
 * A single animated shimmering placeholder rectangle.
 * Use inside custom loading states of other components.
 *
 * @param style - optional style with shimmerColor and base Style properties
 */
@memo
export function ShimmerPattern(
    style?: ShimmerStyle,
): void {
    shimmerPatternImpl(style)
}

@memo
function shimmerPatternImpl(style?: ShimmerStyle): void {
    const shimmerColor = style?.shimmerColor ?? Color.White.withOpacity(0.4f)
    const animState = rememberAnimatedState<number>(() =>
        periodicAnimation<number>(16, (count: long): number => count.toFloat()))

    const onDraw: CustomDraw = (canvas: Canvas, rect: RoundedRectangle): void => {
        // Base fill
        const base = Paint.make()
        base.isAntiAlias = true
        base.color = baseFillColor().value
        canvas.drawRRect(rect, base)
        base.close()

        // Shimmer overlay — read .value inside the draw callback so the controlled
        // scope re-tracks it on every animation tick.
        const sweep = (animState.value % SHIMMER_PERIOD_FRAMES) / SHIMMER_PERIOD_FRAMES
        if (sweep > 0) {
            const sh = Paint.make()
            sh.isAntiAlias = true

            const sw = rect.width * SHIMMER_GAP_RATIO
            const offset = (1.0 - sweep) * (rect.width + sw) - sw

            const grad = LinearGradient.makeForTwoPoints(
                rect.left + offset, rect.top,
                rect.left + offset + sw, rect.bottom,
                [
                    Color.Transparent,
                    Color.White.withOpacity(0.25f),
                    shimmerColor,
                    Color.White.withOpacity(0.25f),
                    Color.Transparent,
                ],
            )
            grad.applyToPaint(sh, rect.toRect())
            canvas.drawRRect(rect, sh)
            sh.close()
            grad.close()
        }
    }

    CanvasCore(
        {
            width: style?.width,
            height: style?.height,
            widthPolicy: style?.widthPolicy ?? SizePolicy.Stretched,
            heightPolicy: style?.heightPolicy ?? SizePolicy.Fixed,
            corners: style?.corners ?? roundedCorners(8),
            clippable: true,
        },
        onDraw,
    )
}

// ---------------------------------------------------------------------------
// Skeleton  -- full-featured loading placeholder
// ---------------------------------------------------------------------------

/**
 * Compute the intrinsic height of the skeleton content (without style overrides).
 */
function intrinsicHeight(style: SkeletonStyle): int {
    const card = style.card ?? false
    const cardH = style.cardHeight ?? 120
    const lines = style.lines ?? 3
    const lineH = style.lineHeight ?? 14
    const lineG = style.lineSpacing ?? 8
    const avatar = style.avatar ?? false
    const avatarSize = style.avatarSize ?? 40

    if (card) {
        return cardH + (2.0 * SKELETON_PAD).toInt()
    }
    const contentH: int = (lines * lineH + (lines - 1) * lineG).toInt()
    if (avatar) {
        const totalWithAvatar = Math.max(avatarSize, contentH) + (2.0 * SKELETON_PAD).toInt()
        return totalWithAvatar.toInt()
    }
    return contentH + (2.0 * SKELETON_PAD).toInt()
}

/**
 * Skeleton loading placeholder component.
 *
 * Renders animated gray placeholder shapes that simulate text lines, an avatar
 * circle, or a card rectangle while content is loading.  A left-to-right
 * shimmer highlight sweeps across the shapes when `animated` is true (default).
 *
 * @param style - SkeletonStyle properties
 * @param content - optional child content rendered below the skeleton
 */
@memo
export function Skeleton(
    style?: SkeletonStyle,
    @memo
    content?: () => void,
): void {
    skeletonImpl(style, content)
}

@memo
function skeletonImpl(
    style?: SkeletonStyle,
    @memo
    content?: () => void,
): void {
    const animated = style?.animated ?? true
    const shimmerColor = style?.shimmerColor ?? Color.White.withOpacity(0.4f)

    // Reactive animation state object — read .value inside the draw callback so
    // the controlled scope re-tracks it on every animation tick.
    let animState: AnimatedState<number> | undefined = undefined
    if (animated) {
        animState = rememberAnimatedState<number>(() =>
            periodicAnimation<number>(16, (count: long): number => count.toFloat()))
    }

    const computedH = intrinsicHeight(style ?? {} as SkeletonStyle)

    const onDraw: CustomDraw = (canvas: Canvas, rect: RoundedRectangle): void => {
        const base = Paint.make()
        base.isAntiAlias = true
        base.color = baseFillColor().value
        drawSkeletonShapes(canvas, rect, base, style ?? {} as SkeletonStyle)

        // Shimmer highlight overlay
        const sweep = animated
            ? (animState!.value % SHIMMER_PERIOD_FRAMES) / SHIMMER_PERIOD_FRAMES
            : 0.0
        if (animated && sweep > 0) {
            const sh = Paint.make()
            sh.isAntiAlias = true

            const contentW = rect.width - 2.0 * SKELETON_PAD
            const sw = contentW * SHIMMER_GAP_RATIO
            const offset = (1.0 - sweep) * (contentW + sw) - sw
            const grad = LinearGradient.makeForTwoPoints(
                rect.left + SKELETON_PAD.toFloat() + offset, rect.top,
                rect.left + SKELETON_PAD.toFloat() + offset + sw, rect.bottom,
                [
                    Color.Transparent,
                    Color.White.withOpacity(0.25f),
                    shimmerColor,
                    Color.White.withOpacity(0.25f),
                    Color.Transparent,
                ],
            )
            grad.applyToPaint(sh, rect.toRect())
            // Redraw all shapes with the shimmer gradient paint
            drawSkeletonShapes(canvas, rect, sh, style ?? {} as SkeletonStyle)
            sh.close()
            grad.close()
        }

        base.close()
    }

    CanvasCore(
        {
            width: style?.width,
            height: style?.height ?? computedH.toDouble(),
            widthPolicy: style?.widthPolicy ?? SizePolicy.Stretched,
            heightPolicy: style?.heightPolicy ?? SizePolicy.Fixed,
            corners: style?.corners ?? roundedCorners(8),
            clippable: true,
            color: style?.backgroundColor,
            alignment: style?.alignment,
            padding: style?.padding,
            stroke: style?.stroke,
            shadow: style?.shadow,
            gradient: style?.gradient,
            filters: style?.filters,
            transforms: style?.transforms,
        },
        onDraw,
        content,
    )
}
