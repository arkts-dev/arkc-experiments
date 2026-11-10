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
import { AnimationSpec, EasingCurve, MutableState, mutableState, remember, scheduleCallback } from "arkui.incremental.runtime"
import { clamp } from '../utils'
import { ScrollAdapterBase, ScrollState, createScrollState } from "./scrollAdapter"
import { NavigationRequest, NavigationResult, NavigationPosition } from "./lazyNavigation"

class LazyMutableAnimatedStateWrapper {
    private _runningWithTranslate: boolean = false
    private _translate: MutableState<float>

    constructor() {
        this._translate = mutableState<float>(0)
    }

    set runningWithTranslate(value: boolean) {
        this._runningWithTranslate = value
        if (!this._runningWithTranslate) {
            this._translate.value = 0
        }
    }

    get runningWithTranslate(): boolean {
        return this._runningWithTranslate
    }

    get translateValue() : float {
        return this._runningWithTranslate ? this._translate.value : 0
    }

    get modified(): boolean {
        return this._translate.modified
    }

    translate(value: float): float {
        this._translate.value += value // translate can accumulate
        return this._translate.value
    }
}

/**
 * Adapter used by a lazy scrollable container.
 *
 * Manages the offset of the current active scrollable content.
 * As the current content is scrolled adapter normally emits consecutive offset changes.
 * However, at the moment of lazy loading, when the active range changes, the offset changes
 * abruptly reflecting the new content position.
 *
 * @see LazyScrollableColumn
 * @see LazyScrollableRow
 */
export class LazyScrollAdapter extends ScrollAdapterBase {
    // private readonly navigationRequest: MutableState<NavigationRequest | undefined>
    private readonly typedAnimationState = new LazyMutableAnimatedStateWrapper()

    /** @internal */
    private _isFreeSizedLazyContent: MutableState<boolean>
    get isFreeSizedLazyContent(): boolean {
        return this._isFreeSizedLazyContent.value
    }
    /** @internal */
    private _shiftOffset : MutableState<float>
    get shiftOffset(): float {
        return this._shiftOffset.value
    }
    /** @internal */
    private _entireContentSize: MutableState<float>
    get entireContentSize(): float {
        return this._entireContentSize.value
    }

    constructor(
        state: ScrollState,
        initialIndex: long = 0,
        initialPosition: NavigationPosition = NavigationPosition.First
    ) {
        super(state)
        this._navigationRequest = mutableState<NavigationRequest | undefined>(new NavigationRequest(initialIndex, initialPosition))
        this._isFreeSizedLazyContent = mutableState(true)
        this._shiftOffset = mutableState<float>(0)
        this._entireContentSize = mutableState<float>(0)
    }

    navigate(index: long = 0,
        position: NavigationPosition = NavigationPosition.First,
        offset: float = 0,
        navigateIfVisible: boolean = true
    ): Promise<NavigationResult> {
        this.invalidateLongScroll()
        const request = new NavigationRequest(index, position, offset, navigateIfVisible)
        this._navigationRequest.value = request
        return request.result()
    }

    navigateOffset(offset: float, navigateIfVisible: boolean = true): Promise<NavigationResult> {
        // The offset is absolute (entire-content) px; navigateImpl resolves it
        // into the target index plus the exact landing offset for fixed-size
        // content, so the scrollbar tracks proportionally instead of slamming
        // to the content beginning.
        return this.navigate(0, NavigationPosition.First, offset, navigateIfVisible)
    }

    override navigateIndex(index: long): Promise<NavigationResult> {
        return this.navigate(index, NavigationPosition.First, 0, true)
    }

    /**
     * @internal
     */
    get __navigationRequest(): NavigationRequest | undefined {
        const request = this._navigationRequest.value
        if (request) scheduleCallback(() => { this._navigationRequest.value = undefined })
        return request
    }

    override get isAnimationChanged(): boolean {
        return super.isAnimationChanged || this.typedAnimationState.modified
    }

    override get offsetAnimated(): float {
        return super.offsetAnimated + this.typedAnimationState.translateValue
    }

    public setScrollAmount(value: float, setNow: boolean): void {
        super.setScrollAmount(value, setNow)
    }

    onAnimationChanged(offsetAnimated: float, adjustAnimation?: boolean, maxOffset: float = this.scrollAmount): float {
        return super.onAnimationChanged(offsetAnimated, false, maxOffset)
    }

    getAdjustedOffset(maxOffset: float, adjustAnimation?: boolean): float {
        // get offset and preserve animation
        return super.getAdjustedOffset(maxOffset, false)
    }

    stopScrolling(stopOffset?: float | undefined): void {
        this.invalidateLongScroll()
        if (this.typedAnimationState.runningWithTranslate) {
            // set the offset to the last translated value
            super.stopScrolling(this.offsetAnimated)
            this.typedAnimationState.runningWithTranslate = false
        } else {
            super.stopScrolling(stopOffset)
        }
    }

    protected override scrollToImpl(value: float, onStartEvent: boolean = true): void {
        if (this.typedAnimationState.runningWithTranslate) {
            this.typedAnimationState.runningWithTranslate = false
        }
        super.scrollToImpl(value, onStartEvent)
    }

    onDragEnd(): void {
        super.onDragEnd()
        this.typedAnimationState.runningWithTranslate = true
    }

    /**
     * Token of an in-flight long-distance animated scroll; bumped to cancel.
     */
    private longScrollToken: number = 0

    private invalidateLongScroll(): void {
        this.longScrollToken++
    }

    /**
     * Animate scroll to an offset given in entire-content coordinates, the
     * same space {@link onOffsetChanged} reports.
     *
     * The materialized active range only spans ~capacity pages, so a long
     * distance cannot be animated through directly: the tween would clamp at
     * the window edge. Instead jump most of the distance instantly (the
     * RecyclerView LinearSmoothScroller approach) and animate only the final
     * approach, which keeps the motion bounded and smooth no matter how far
     * away the target is. The tail is kept short enough to cross at most one
     * range boundary, which the regular shift machinery absorbs.
     */
    override animateScrollTo(offset: float, animation?: Partial<AnimationSpec>, scrollFrom?: float): void {
        this.invalidateLongScroll()
        const entireEnd = Math.max(0, this._entireContentSize.value - this.viewSize)
        offset = clamp(offset, 0, entireEnd).toFloat()
        const entireFrom = this._shiftOffset.value + this.contentOffset
        // tail short enough to fit into the active window together with the
        // viewport; scrollAmount is not consulted: right after a navigation
        // the range has just been rebuilt and scrollAmount may still be 0
        let tail = (0.75 * this.viewSize).toFloat()
        // jump only when animating would mill through more than ~2 windows
        const jumpThreshold = 4 * this.viewSize
        const distance = (offset - entireFrom).toFloat()
        // A tween cannot reach beyond the active window: it clamps at the edge
        // and stalls short of the target. Jump for any out-of-window target,
        // shrinking the tail so the jump stays between the current position
        // and the target.
        const localTarget = (offset - this._shiftOffset.value).toFloat()
        const beyondWindow = this.scrollAmount > 0 && (localTarget > this.scrollAmount + 1 || localTarget < -1)
        if (Math.abs(distance) < 2 * tail) tail = (0.5 * Math.abs(distance)).toFloat()
        if (tail > 0 && (Math.abs(distance) > jumpThreshold || beyondWindow)) {
            let jumpEntire = (distance > 0 ? offset - tail : offset + tail).toFloat()
            // never jump behind the current position: when the tail covers the
            // whole distance the tween plus the range-shift machinery handle it
            jumpEntire = clamp(jumpEntire, Math.min(entireFrom, offset), Math.max(entireFrom, offset)).toFloat()
            if (Math.abs(jumpEntire - entireFrom) > 1) {
                const navigation = this.navigate(0, NavigationPosition.First, clamp(jumpEntire, 0, entireEnd).toFloat(), false)
                const token = this.longScrollToken
                // the tail must start only after the teleport landed: the
                // navigation applies its landing offset from a scheduled
                // callback, and animating against the stale window base
                // computes a garbage local target
                navigation.then((_result: NavigationResult): void => {
                    scheduleCallback(() => this.pollLongScroll(token, offset, tail, animation, 0))
                }).catch((_error: Error): void => { })
                return
            }
        }
        this.animateLocalWithTranslate((offset - this._shiftOffset.value).toFloat(), animation,
            scrollFrom != undefined ? (scrollFrom - this._shiftOffset.value).toFloat() : undefined)
    }

    private pollLongScroll(token: number, target: float, tail: float, animation: Partial<AnimationSpec> | undefined, n: number): void {
        if (token != this.longScrollToken) return // superseded or cancelled
        const entire = this._shiftOffset.value + this.contentOffset
        const remaining = Math.abs(target - entire)
        if (n > 12 || remaining <= Math.max(1.5 * tail, this.viewSize)) {
            // the teleport landed (or waited long enough): animate the tail
            let spec: Partial<AnimationSpec> = animation ?? {}
            if (animation?.duration == undefined) {
                spec = {
                    duration: clamp(remaining * 0.45 + 150, 250, 700).toInt(),
                    easing: animation?.easing,
                    onStart: animation?.onStart,
                    onEnd: animation?.onEnd,
                }
            }
            this.animateLocalWithTranslate((target - this._shiftOffset.value).toFloat(), spec)
            return
        }
        scheduleCallback(() => this.pollLongScroll(token, target, tail, animation, n + 1))
    }

    private animateLocalWithTranslate(offset: float, animation?: Partial<AnimationSpec>, scrollFrom?: float): void {
        this.animateScrollLocal(offset, animation, scrollFrom)
        if (this.typedAnimationState.runningWithTranslate) {
            this.typedAnimationState.translate(- this.typedAnimationState.translateValue)
        }
        this.typedAnimationState.runningWithTranslate = true
    }

    /**
     * Wheel and keyboard deltas apply in entire-content coordinates for lazy
     * content, matching the offsets reported by {@link onOffsetChanged}.
     * The base is the pending scroll target (`_offsetToScroll`), not the
     * applied offset: chained deltas (rapid wheel notches) arrive faster
     * than the animation applies them, and re-basing each delta on the
     * lagged applied offset collapses the chain into a single step.
     */
    override scrollBy(delta: float, duration?: int, easing?: EasingCurve, onStart?: () => void, onEnd?: () => void): void {
        this.animateScrollTo((this._shiftOffset.value + this._offsetToScroll + delta).toFloat(),
            { duration: duration, easing: easing, onStart: onStart, onEnd: onEnd })
    }

    protected override sendOffsetChangedCallback(contentOffset: float, contentSize: float): void {
        super.sendOffsetChangedCallback(contentOffset + this._shiftOffset.value, this._entireContentSize.value)
    }

    setOffsetWithRangeShift(newOffset: float, hasRangeShift: boolean = false, currentOffset?: float): void {

        if (hasRangeShift) {
            // if drag in progress
            if (currentOffset != undefined) {
                this._initialDragOffset = this._initialDragOffset + newOffset - currentOffset
            }

            // if animation in progress
            if (this.typedAnimationState.runningWithTranslate) {
                if (currentOffset != undefined) {
                    this.typedAnimationState.translate(newOffset - currentOffset)
                    // rebase the pending target into the new window coordinates,
                    // the same delta the translate applies to the running tween;
                    // a stale old-window target makes the next scrollBy (which
                    // adds the already updated shiftOffset) double-count the shift
                    this._offsetToScroll = (this._offsetToScroll + newOffset - currentOffset).toFloat()
                }
                return
            }
        }
        // route through the virtual override: it is the only place that resets
        // runningWithTranslate, and a stale translate here makes the next
        // composition read offsetAnimated as (fresh snap + stale translate)
        // and push the offset away from the navigation landing
        this.scrollToImpl(newOffset, false)
    }

    updateLazyModel(isFreeSizedLazyContent: boolean, entireContentSize: float, shiftOffset: float): void {
        this._isFreeSizedLazyContent.value = isFreeSizedLazyContent
        this._entireContentSize.value = entireContentSize
        // no offset callback here: the paired offset write in setOffset() emits
        // the single continuous change covering both shiftOffset and contentOffset
        this._shiftOffset.value = shiftOffset
    }
}

/**
 * Remembers {@link LazyScrollAdapter}.
 *
 * @param initialIndex the initial items index to navigate to on first show
 * @param initialPosition the initial navigated items position
 *
 */
@memo()
export function rememberLazyScrollAdapter(
    initialIndex: long = 0,
    initialPosition: NavigationPosition = NavigationPosition.First,
    initialOffset: float = 0
): LazyScrollAdapter {
    return remember<LazyScrollAdapter>(() => new LazyScrollAdapter(
        createScrollState(initialOffset), initialIndex, initialPosition))
}
