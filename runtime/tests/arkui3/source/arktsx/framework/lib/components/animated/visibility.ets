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
    MutableAnimatedState,
    RunEffect,
    animation,
    constAnimation,
    rememberMutableAnimatedState,
} from 'arkui.incremental.runtime'
import { UseAnimatedLayout } from './layout'
import { ProgressListener, joinListeners } from './progress'
import { Component, UseComponentInfo, UseStyle } from '../component'
import { Style } from '../style'
import {
    TransformRotateOptions,
    TransformScaleOptions,
    TransformTranslateOptions,
    VisualFilters,
    VisualTransforms,
    filters,
    transforms,
} from '../../graphics'
import { Alignment, SizePolicy, UseBoxLayout } from '../../layout'
import { lerp } from '../../utils'

export interface AnimatedOptions {
    /**
     * The duration of the transition animation.
     * If this option is not defined, the default duration is used.
     * If this option is set to `0`, the visibility will be switched immediately.
    */
    // @SuppressWarnings("optional-interface-property")
    duration?: int
    /**
     * The delay for the transition animation.
     * The default delay is `0` ms if this option is not defined.
     */
    // @SuppressWarnings("optional-interface-property")
    delay?: int
    /**
     * The easing function that specifies the rate of change over time.
     * By default, the linear function is used.
     */
    // @SuppressWarnings("optional-interface-property")
    easing?: EasingCurve
    /**
     * The opacity that the animated content fades toward in its hidden state.
     * It is `1` by default, so the opacity of the animated content does not change during the transition.
     * A static `opacity` or `filters` in this style applies to the content wrapper for its whole
     * lifetime and does not animate — use this option for the transition opacity.
     */
    // @SuppressWarnings("optional-interface-property")
    fadeTo?: number
    /**
     * The direction in which the animated content should move during the transition.
     * If this option is set to `Alignment.Center`, the animated content will not be moved.
     * Note that the `translate` option is ignored if this option is defined.
     */
    // @SuppressWarnings("optional-interface-property")
    slide?: Alignment
    /**
     * The position to which the animated content should move during the transition.
     * Note that this option is ignored, if the `slide` option is defined.
     */
    // @SuppressWarnings("optional-interface-property")
    translate?: TransformTranslateOptions
    /**
     * The rotation angle of animated content during the transition.
     */
    // @SuppressWarnings("optional-interface-property")
    rotate?: TransformRotateOptions
    /**
     * The scaling factor that the animated content should use during the transition.
     */
    // @SuppressWarnings("optional-interface-property")
    scale?: TransformScaleOptions
    /**
     * This callback is called during the transition with the normalized visibility progress.
     * Its input parameter ranges from 0 (hidden) to 1 (shown).
     */
    // @SuppressWarnings("optional-interface-property")
    onProgress?: ProgressListener
}

export interface AnimatedStyle extends AnimatedOptions, Style {
    /**
     * It overrides some options of transition from a hidden state to a visible state.
     */
    // @SuppressWarnings("optional-interface-property")
    onShow?: AnimatedOptions
    /**
     * It overrides some options of transition from a visible state to a hidden state.
     */
    // @SuppressWarnings("optional-interface-property")
    onHide?: AnimatedOptions
    /**
     * It specifies whether the content should be resized horizontally during transition or not.
     * The default value is false, if this option is not defined.
     */
    // @SuppressWarnings("optional-interface-property")
    animateWidth?: boolean
    /**
     * It specifies whether the content should be resized vertically during transition or not.
     * The default value is false, if this option is not defined.
     */
    // @SuppressWarnings("optional-interface-property")
    animateHeight?: boolean
    /**
     * It specifies whether the content should be visible or not when added to a composition.
     * If this option is not defined, the component visibility is automatically determined.
     */
    // @SuppressWarnings("optional-interface-property")
    visibleOnAppear?: boolean
    /**
     * It specifies whether the content should be disposed when hidden or not.
     * The default value is false, if this option is not defined.
     */
    // @SuppressWarnings("optional-interface-property")
    disposeOnHide?: boolean
}

/**
 * Shows or hides the content with a transition animation.
 * @param visible - visibility state that controls the transition animation
 * @param style - style for the content wrapper and options for the transition animation
 * @param content - custom content, which visibility is processed
 */
@memo
export function AnimatedVisibility(
    visible: boolean,
    style: AnimatedStyle,
    @memo content: () => void
): void {
    const state = rememberProgressState(style.visibleOnAppear ?? visible, style)
    RunEffect(visible, (value: boolean) => {
        state.value = value ? 1 : 0
    })
    const value = computeProgressValue(visible, style, state.value)
    AnimatedVisibilityImpl(visible, value, style, content)
}

/**
 * Creates the animated progress state that drives the transition.
 * It holds 1 while shown and 0 while hidden, and eases towards the target in between.
 * Enter and exit take their own duration and delay from the style.
 * @param visible - the initial visibility
 * @param style - style carrying the enter and exit animation settings
 */
@memo
function rememberProgressState(visible: boolean, style: AnimatedStyle): MutableAnimatedState<number> {
    return rememberMutableAnimatedState<number>(visible ? 1 : 0, (from: number, to: number) => {
        if (to == 1 && to > from) {
            return animation({
                duration: style.onShow?.duration ?? style.duration,
                delay: style.onShow?.delay ?? style.delay,
            }, Easing.Linear, Math.max(0, 1 - to + from))
        }
        if (to == 0 && to < from) {
            return animation({
                duration: style.onHide?.duration ?? style.duration,
                delay: style.onHide?.delay ?? style.delay,
            }, Easing.LinearReversed, Math.max(0, 1 + to - from))
        }
        return constAnimation(to)
    })
}

/**
 * Resolves the transition value the effects are applied with.
 * It is the raw progress, eased for the direction being animated towards,
 * and the ends stay exact.
 * @param visible - which direction the transition is going
 * @param style - style carrying the easing of the current direction
 * @param progress - the raw progress of the animated state
 */
@memo
function computeProgressValue(visible: boolean, style: AnimatedStyle, progress: number): number {
    const onProgress = getProgressListener(visible, style)
    if (onProgress) RunEffect(progress, onProgress)
    if (progress <= 0) return 0
    if (progress >= 1) return 1
    if (!visible) {
        const easing = style.onHide?.easing
        if (easing) return 1 - easing(1 - progress)
    }
    const options = visible ? style.onShow : style.onHide
    const easing = options?.easing ?? style.easing
    return easing ? easing(progress) : progress
}

/**
 * Combines the common progress listener with the one of the current direction,
 * so that both are called during the transition.
 */
@memo
function getProgressListener(visible: boolean, style: AnimatedStyle): ProgressListener | undefined {
    const options = visible ? style.onShow : style.onHide
    return joinListeners(style.onProgress, options?.onProgress)
}

/**
 * Builds the animated content.
 * The outer node carries the layout the transition drives,
 * and the inner one carries the effects.
 * @param visible - which direction the transition is going
 * @param transition - the resolved progress of the transition
 * @param style - style for the content wrapper and options for the transition animation
 * @param content - custom content, which visibility is processed
 */
@memo
function AnimatedVisibilityImpl(
    visible: boolean,
    transition: number,
    style: AnimatedStyle,
    @memo
    content: () => void
) {
    Component({
        widthPolicy: style.animateWidth === true ? SizePolicy.Wrapped : SizePolicy.Stretched,
        heightPolicy: style.animateHeight === true ? SizePolicy.Wrapped : SizePolicy.Stretched,
    }) {
        UseStyle(style)
        UseComponentInfo({ name: 'AnimatedVisibility' })
        UseAnimatedLayout(
            (width: number) => getX(visible, style, width) * (1 - transition),
            (height: number) => getY(visible, style, height) * (1 - transition),
            (width: number) => style.animateWidth === true ? transition * width : width,
            (height: number) => style.animateHeight === true ? transition * height : height)
        if (style.disposeOnHide !== true || transition > 0) {
            Component({
                filters: getFilters(visible, transition, style),
                transforms: getTransforms(visible, transition, style),
                sizePolicy: SizePolicy.Wrapped,
            }) {
                UseBoxLayout()
                UseComponentInfo({ name: 'AnimatedVisibility' })
                content()
            }
        }
    }
}

/**
 * Picks the translation of the current direction.
 * It is ignored when a slide is configured,
 * since both describe the same movement.
 * @param style - style carrying the fallback translation
 * @param options - options of the direction being animated
 */
function getTranslate(style: AnimatedStyle, options?: AnimatedOptions): TransformTranslateOptions | undefined {
    return options?.slide === undefined
        ? options?.translate
        : style.slide === undefined
            ? style.translate
            : undefined
}

/**
 * Horizontal offset the content is pulled out by while hidden.
 * It is negative for a slide from the start side and positive for the end side.
 * A centered slide or an explicit translation gives `0`.
 * @param visible - which direction the transition is going
 * @param style - style carrying the slide of the transition
 * @param width - the content width the offset is measured against
 */
function getX(visible: boolean, style: AnimatedStyle, width: number): number {
    if (width > 0) {
        const options = visible ? style.onShow : style.onHide
        const translate = getTranslate(style, options)
        // @SuppressWarnings("implicit-truthiness")
        if (translate) { return translate.x ?? 0 }
        // @SuppressWarnings("non-exhaustive-switch")
        switch (options?.slide ?? style.slide ?? Alignment.Center) {
            case Alignment.StartTop:
            case Alignment.StartCenter:
            case Alignment.StartBottom:
                return -width
            case Alignment.EndTop:
            case Alignment.EndCenter:
            case Alignment.EndBottom:
                return width
        }
    }
    return 0
}

/**
 * Vertical offset the content is pulled out by while hidden,
 * as {@link getX} does for the horizontal axis.
 * @param visible - which direction the transition is going
 * @param style - style carrying the slide of the transition
 * @param height - the content height the offset is measured against
 */
function getY(visible: boolean, style: AnimatedStyle, height: number): number {
    if (height > 0) {
        const options = visible ? style.onShow : style.onHide
        const translate = getTranslate(style, options)
        // @SuppressWarnings("implicit-truthiness")
        if (translate) { return translate.y ?? 0 }
        // @SuppressWarnings("non-exhaustive-switch")
        switch (options?.slide ?? style.slide ?? Alignment.Center) {
            case Alignment.StartTop:
            case Alignment.CenterTop:
            case Alignment.EndTop:
                return -height
            case Alignment.StartBottom:
            case Alignment.CenterBottom:
            case Alignment.EndBottom:
                return height
        }
    }
    return 0
}

/**
 * Opacity filter for the transition.
 * It is `undefined` when the content is fully shown,
 * so no filter is applied in the settled state.
 * @param visible - which direction the transition is going
 * @param transition - the resolved progress of the transition
 * @param style - style carrying the fade of the transition
 */
@memo
function getFilters(visible: boolean, transition: number, style: AnimatedStyle): VisualFilters | undefined {
    if (transition < 1) {
        const options = visible ? style.onShow : style.onHide
        const opacity = normalize(transition, 1, options?.fadeTo ?? style?.fadeTo ?? 1)
        if (opacity < 1) {
            return filters().opacity(opacity)
        }
    }
    return undefined
}

/**
 * Rotation and scale for the transition.
 * It is `undefined` when both are at rest,
 * so no transform is applied in the settled state.
 * @param visible - which direction the transition is going
 * @param transition - the resolved progress of the transition
 * @param style - style carrying the transforms of the transition
 */
@memo
function getTransforms(visible: boolean, transition: number, style: AnimatedStyle): VisualTransforms | undefined {
    if (transition == 1) return undefined
    const options = visible ? style.onShow : style.onHide
    const rotate = options?.rotate ?? style?.rotate
    const angle = normalize(transition, 0, rotate?.angle ?? 0)
    const scale = options?.scale ?? style?.scale
    const x = normalize(transition, 1, scale?.x ?? 1)
    const y = normalize(transition, 1, scale?.y ?? 1)
    if (angle == 0 && x == 1 && y == 1) return undefined
    const result = transforms()
    if (angle != 0) result.rotate(rotateOptions(angle, rotate))
    if (x != 1 || y != 1) result.scale(scaleOptions(x, y, scale))
    return result
}

/**
 * Interpolates the value the content has
 * while hidden towards the one it has when shown.
 * @param transition - the resolved progress of the transition
 * @param target - the value the content has when fully shown
 * @param source - the value the content has when fully hidden
 */
function normalize(transition: number, target: number, source: number): number {
    return source === target ? target : lerp(transition, source, target)
}

/**
 * Copies the rotation options with the animated angle
 * and everything else as configured.
 */
@memo
function rotateOptions(angle: number, options?: TransformRotateOptions): TransformRotateOptions {
    return {
        type: options?.type,
        angle: Double.toFloat(angle),
        x: options?.x,
        y: options?.y,
        z: options?.z,
        pivotX: options?.pivotX,
        pivotY: options?.pivotY,
        pivotZ: options?.pivotZ,
    }
}

/**
 * Copies the scale options with the animated factors
 * and everything else as configured.
 */
@memo
function scaleOptions(x: number, y: number, options?: TransformScaleOptions): TransformScaleOptions {
    return {
        type: options?.type,
        x: Double.toFloat(x),
        y: Double.toFloat(y),
        z: options?.z,
        pivotX: options?.pivotX,
        pivotY: options?.pivotY,
        pivotZ: options?.pivotZ,
    }
}
