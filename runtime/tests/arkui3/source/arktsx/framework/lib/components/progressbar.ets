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
import {
    periodicAnimation,
    rememberAnimatedState,
    rememberNumberTransition,
} from 'arkui.incremental.runtime'
import { Canvas, Paint, PaintMode, PaintStrokeCap, RoundedRectangle } from 'arktsx.graphics'
import { CanvasCore } from './canvas'
import { UseStyle, UseComponentInfo } from './component'
import { Style } from './style'
import { Color } from '../graphics/color'
import { RoundedCorners, roundedCorners } from '../graphics/corners'
import { SizePolicy } from '../layout/policy'

/**
 * Extended style for configuring a linear progress bar.
 */
export interface ProgressBarStyle extends Style {
    /** Color of the track background. */
    // @SuppressWarnings("optional-interface-property")
    trackColor?: Color
    /** Color of the progress fill. */
    // @SuppressWarnings("optional-interface-property")
    progressColor?: Color
    /** Height of the progress bar in dp. Default 4. */
    // @SuppressWarnings("optional-interface-property")
    height?: number
    /** Rounded corners for the track. Defaults to fully rounded (height/2). */
    // @SuppressWarnings("optional-interface-property")
    corners?: RoundedCorners
    /** If true, shows an animated indeterminate (marching stripe) progress bar. */
    // @SuppressWarnings("optional-interface-property")
    indeterminate?: boolean
    /** Duration of the value change animation in milliseconds. Default 200. */
    // @SuppressWarnings("optional-interface-property")
    animationDuration?: int
}

/**
 * Extended style for configuring a circular progress indicator.
 */
export interface CircularProgressStyle extends Style {
    /** Width of the stroke in dp. Default 4. */
    // @SuppressWarnings("optional-interface-property")
    strokeWidth?: number
    /** Color of the track circle. */
    // @SuppressWarnings("optional-interface-property")
    trackColor?: Color
    /** Color of the progress arc. */
    // @SuppressWarnings("optional-interface-property")
    progressColor?: Color
    /** Size (width and height) of the circular indicator in dp. Default 32. */
    // @SuppressWarnings("optional-interface-property")
    indicatorSize?: number
    /** Duration of the value change animation in milliseconds. Default 200. */
    // @SuppressWarnings("optional-interface-property")
    animationDuration?: int
}

const DEFAULT_ANIMATION_DURATION = 200
const INDETERMINATE_STRIPE_WIDTH = 0.25

/**
 * A horizontal linear progress bar.
 *
 * Displays progress as a filled bar inside a track. Supports determinate mode
 * (0-100 value) and indeterminate mode (animated marching stripe).
 *
 * Value changes are animated using `rememberNumberTransition` when going from
 * zero to a positive value or vice versa.
 *
 * @param value - current progress (0-100), tracked by @memo as a primitive.
 * @param style - visual configuration options
 */
@memo
export function ProgressBar(value: number, style?: ProgressBarStyle): void {
    const height = style?.height ?? 4
    const trackColor = style?.trackColor ?? Color.rgb(230, 230, 234)
    const progressColor = style?.progressColor ?? Color.rgb(10, 132, 255)
    const indeterminate = style?.indeterminate ?? false
    const animDuration = style?.animationDuration ?? DEFAULT_ANIMATION_DURATION

    if (indeterminate) {
        const animState = rememberAnimatedState<number>(() =>
            periodicAnimation<number>(16, (count: long): number => count.toFloat())
        , true)

        CanvasCore({
            height: height,
            widthPolicy: SizePolicy.Stretched,
            clippable: true,
            corners: style?.corners ?? roundedCorners(height / 2),
        } as Style, (canvas: Canvas, rect: RoundedRectangle) => {
            drawTrack(canvas, rect, trackColor)
            drawIndeterminateStripe(canvas, rect, progressColor, animState.value)
        }) {
            UseComponentInfo({ name: "ProgressBar" })
            // @SuppressWarnings("implicit-truthiness")
            if (style) UseStyle(style)
        }
    } else {
        const animation = animDuration > 0 ? rememberNumberTransition(value > 0, animDuration) : undefined
        // @SuppressWarnings("implicit-truthiness")
        const displayRatio = () => animation ? animation.value * clamp(value / 100.0, 0.0, 1.0) : clamp(value / 100.0, 0.0, 1.0)

        CanvasCore({
            height: height,
            widthPolicy: SizePolicy.Stretched,
            clippable: true,
            corners: style?.corners ?? roundedCorners(height / 2),
        } as Style, (canvas: Canvas, rect: RoundedRectangle) => {
            drawTrack(canvas, rect, trackColor)
            if (displayRatio() > 0) {
                drawProgressFill(canvas, rect, progressColor, displayRatio())
            }
        }) {
            UseComponentInfo({ name: "ProgressBar" })
            // @SuppressWarnings("implicit-truthiness")
            if (style) UseStyle(style)
        }
    }
}

/**
 * A circular progress indicator.
 *
 * Supports determinate mode (0-100 value drawn as an arc) and indeterminate
 * mode (continuously rotating arc). When `value` is undefined, the
 * indeterminate spinner is shown.
 *
 * @param value - current progress (0-100), undefined for indeterminate spinner.
 * @param style - visual configuration options
 */
@memo
export function CircularProgress(value: number | undefined, style?: CircularProgressStyle): void {
    const strokeWidth = style?.strokeWidth ?? 4
    const indicatorSize = style?.indicatorSize ?? 32
    const trackColor = style?.trackColor ?? Color.rgb(230, 230, 234)
    const progressColor = style?.progressColor ?? Color.rgb(10, 132, 255)
    const animDuration = style?.animationDuration ?? DEFAULT_ANIMATION_DURATION
    const v = value

    if (v === undefined) {
        const animState = rememberAnimatedState<number>(() =>
            periodicAnimation<number>(16, (count: long): number => count.toFloat())
        , true)

        CanvasCore({
            color: Color.Transparent,
            width: indicatorSize,
            height: indicatorSize,
            clippable: false,
        } as Style, (canvas: Canvas, rect: RoundedRectangle) => {
            drawCircularSpinner(canvas, rect, strokeWidth, progressColor, animState.value)
        })
        // Deliberately no UseStyle here: the theme's CircularProgress style adds
        // a stroke border that renders as an unwanted box around the spinner.
    } else {
        const animation = animDuration > 0 ? rememberNumberTransition(v > 0, animDuration) : undefined
        // @SuppressWarnings("implicit-truthiness")
        const displayRatio = () => animation ? animation.value * clamp(v / 100.0, 0.0, 1.0) : clamp(v / 100.0, 0.0, 1.0)

        CanvasCore({
            color: Color.Transparent,
            width: indicatorSize,
            height: indicatorSize,
            clippable: false,
        } as Style, (canvas: Canvas, rect: RoundedRectangle) => {
            drawCircularTrack(canvas, rect, strokeWidth, trackColor)
            if (displayRatio() > 0) {
                drawCircularArc(canvas, rect, strokeWidth, progressColor, displayRatio())
            }
        }) {
            UseComponentInfo({ name: "CircularProgress" })
            // @SuppressWarnings("implicit-truthiness")
            if (style) UseStyle(style)
        }
    }
}

// ---- Drawing helpers ----

function drawTrack(canvas: Canvas, rect: RoundedRectangle, color: Color): void {
    const paint = Paint.make()
    paint.color = color.value
    paint.isAntiAlias = true
    canvas.drawRect(rect.left, rect.top, rect.right, rect.bottom, paint)
    paint.close()
}

function drawProgressFill(canvas: Canvas, rect: RoundedRectangle, color: Color, ratio: number): void {
    const paint = Paint.make()
    paint.color = color.value
    paint.isAntiAlias = true
    const fillWidth = rect.width * ratio
    canvas.drawRect(rect.left, rect.top, (rect.left + fillWidth).toFloat(), rect.bottom, paint)
    paint.close()
}

function drawIndeterminateStripe(canvas: Canvas, rect: RoundedRectangle, color: Color, animValue: number): void {
    const paint = Paint.make()
    paint.color = color.value
    paint.isAntiAlias = true

    const phaseDuration = 80.0
    const pattern = (animValue % phaseDuration) / phaseDuration // 0..1 repeating
    const stripeLeft = rect.left + (pattern * (1 + INDETERMINATE_STRIPE_WIDTH) - INDETERMINATE_STRIPE_WIDTH) * rect.width
    const stripeRight = stripeLeft + INDETERMINATE_STRIPE_WIDTH * rect.width

    canvas.drawRect(stripeLeft.toFloat(), rect.top, stripeRight.toFloat(), rect.bottom, paint)
    paint.close()
}

function drawCircularTrack(canvas: Canvas, rect: RoundedRectangle, strokeWidth: number, color: Color): void {
    const paint = Paint.make()
    paint.color = color.value
    paint.mode = PaintMode.STROKE
    paint.strokeWidth = strokeWidth.toFloat()
    paint.isAntiAlias = true

    const cx = rect.left + rect.width / 2
    const cy = rect.top + rect.height / 2
    const radius = ((Math.min(rect.width.toDouble(), rect.height.toDouble()) - strokeWidth) / 2).toFloat()

    canvas.drawCircle(cx, cy, radius, paint)
    paint.close()
}

function drawCircularArc(canvas: Canvas, rect: RoundedRectangle, strokeWidth: number, color: Color, ratio: number): void {
    const paint = Paint.make()
    paint.color = color.value
    paint.mode = PaintMode.STROKE
    paint.strokeWidth = strokeWidth.toFloat()
    paint.strokeCap = PaintStrokeCap.ROUND
    paint.isAntiAlias = true

    const cx = rect.left + rect.width / 2
    const cy = rect.top + rect.height / 2
    const radius = ((Math.min(rect.width.toDouble(), rect.height.toDouble()) - strokeWidth) / 2).toFloat()

    const left = cx - radius
    const top = cy - radius
    const right = cx + radius
    const bottom = cy + radius

    // Start from 12 o'clock (-90 degrees), sweep clockwise
    canvas.drawArc(left.toFloat(), top.toFloat(), right.toFloat(), bottom.toFloat(),
        (-90.0).toFloat(), (360.0 * ratio).toFloat(), false, paint)
    paint.close()
}

function drawCircularSpinner(canvas: Canvas, rect: RoundedRectangle, strokeWidth: number, color: Color, animValue: number): void {
    const paint = Paint.make()
    paint.color = color.value
    paint.mode = PaintMode.STROKE
    paint.strokeWidth = strokeWidth.toFloat()
    paint.strokeCap = PaintStrokeCap.ROUND
    paint.isAntiAlias = true

    const cx = rect.left + rect.width / 2
    const cy = rect.top + rect.height / 2
    const radius = ((Math.min(rect.width.toDouble(), rect.height.toDouble()) - strokeWidth) / 2).toFloat()

    const left = cx - radius
    const top = cy - radius
    const right = cx + radius
    const bottom = cy + radius

    // Continuous rotation: ~240 degrees/second at 60fps
    const rotation = (animValue * 4) % 360
    const sweepAngle = 100.0

    canvas.drawArc(left.toFloat(), top.toFloat(), right.toFloat(), bottom.toFloat(),
        (rotation - 90.0).toFloat(), sweepAngle.toFloat(), false, paint)
    paint.close()
}

function clamp(value: number, min: number, max: number): number {
    return Math.min(Math.max(value, min), max)
}
