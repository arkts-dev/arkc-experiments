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
    AnimationOptions,
    Easing,
    EasingCurve,
    MutableState,
    animatedState,
    constAnimation,
    mutableState,
    numberAnimation,
    remember,
    rememberControlledScope,
    scheduleCallback,
} from 'arkui.incremental.runtime'
import { clamp, smoothstep } from '../utils'
import { ComponentNode, UseStyle } from "../components/component"
import { Orientation } from "./policy"
import { Direction } from "./direction"
import { DragAnimationState, DragSupport, OverDragSupport, UseDragSupport, UseWheelSupport, WheelSupport, VelocityTracker, FLING_TIME_CONSTANT_MS, FLING_MIN_VELOCITY, exponentialDecayEasing, WHEEL_SCROLL_EASING } from "./dragHelper"
import { NavigationRequest, NavigationResult } from "./lazyNavigation"
import { Rect, Key, KeyboardEvent, Platform } from "arktsx.graphics"
import { nearEqual, stronglyLess } from "./utils"

/**
 * Edges to scroll to
 */
export enum Edges {
    Top,
    Center,
    Bottom,
    Baseline,
    Start,
    Middle,
    End
}

/**
 * Represents current scroll offset in percents [0..1].
 */
export interface ScrollState {
    /**
     * Current value of the scroll state as a mutable value.
     * You should not change state value from a memo code.
     */
    value: float
    /**
     * @return `true` if scroll state was modified since last UI computations
     * @internal
     */
    readonly modified: boolean
}

/**
 * Class that stores state that represents current scroll offset in percents.
 */
class ScrollStateImpl implements ScrollState {
    /**
     * Current scroll offset.
     */
    private _offsetValue: MutableState<float>

    constructor(offset: float, eps: float = 0.0001f) {
        offset = clamp(offset, 0, 1).toFloat()
        this._offsetValue = mutableState(offset)
    }

    set value(newOffset: float) {
        this._offsetValue.value = clamp(newOffset, 0, 1).toFloat()
    }

    get value(): float {
        return this._offsetValue.value
    }

    get modified(): boolean {
        return this._offsetValue.modified
    }
}

/**
 * @param position - initial relative scroll offset in percents [0..1]
 * @returns new scroll state
 */
export function createScrollState(position: float = 0): ScrollState {
    return new ScrollStateImpl(position)
}

/**
 * @param position - initial relative scroll offset in percents [0..1]
 * @returns scroll state that is remembered across recompositions
 */
@memo
export function rememberScrollState(position: float = 0): ScrollState {
    return remember(() => createScrollState(position))
}

export interface ScrollCondition {
    /**
     * Index of the component on the top of scrollable content.
     */
    index: float
    /**
     * Current content offset.
     */
    offset: float,
    /**
     * Current scroll direction.
     */
    direction: Direction,
    /**
     * Current scrollable component viewSize
     */
    viewSize: float, 
    /**
     * Current content length
     */
    contentSize: float, 
    /**
     * Current scroll status (animation source)
     */
    animationState: DragAnimationState,
}

export interface ScrollAdapterArkUI {
    // @SuppressWarnings("optional-interface-property")
    onAnimationStart?: (deltaOffset: float) => void
    // @SuppressWarnings("optional-interface-property")
    onAnimationEnds?: (offset: float) => void
    // @SuppressWarnings("optional-interface-property")
    onOffsetChanged?: (scrollCondition: ScrollCondition) => void
    // @SuppressWarnings("optional-interface-property")
    onLayout?: () => void
    // @SuppressWarnings("optional-interface-property")
    _indexToScrollAsync?: long
    scrollToIndex(index: long): void
}

export interface ScrollAdapterIndex {
    contentIndex: long
    navigateIndex(index: long): Promise<NavigationResult>
    readonly navigationRequest: NavigationRequest | undefined
    resolveNavigationRequest(bounds?: Rect): void
}

export interface ScrollAdapterLayout {
    getAdjustedOffset(maxOffset: float, adjustAnimation: boolean): float
    contentSize: float
    viewSize: float
}

export interface ScrollAdapterPrivate {
    /** relative scroll offset in percents [0..1] */
    readonly state: float
    readonly offsetAnimated: float
    readonly isAnimationChanged: boolean
    readonly isAnimationRunning: boolean
    readonly isOffsetModified: boolean
    readonly direction: Direction
    onAnimationChanged(offsetAnimated: float, adjustAnimation?: boolean, maxOffset?: float): float
    forceOffset(contentOffset: float, forceDirection?: Direction, stopAnimation?: boolean, setNow?: boolean): void
    @memo
    bindToCurrentComponent(): void
}

export interface ScrollAdapter extends ScrollAdapterArkUI, ScrollAdapterIndex, ScrollAdapterLayout, ScrollAdapterPrivate, OverDragSupport, DragSupport, WheelSupport {
    /** current offset of a scrollable content */
    readonly contentOffset: float
    /** maximal offset of a scrollable content */
    readonly scrollAmount: float
    /** Scroll delta in pixels by one step (keyboard arrow or similar) */
    scrollStep: float
    /**
     * @param delta - suggested change for the current offset
     * @param duration - duration of the offset animation (150 by default)
     * @param easing - optional way in which a motion tween proceeds (EaseOut by default)
     * @param onStart - called when the animation has started
     * @param onEnd - called when the animation has reached the target value
     */
    scrollBy(delta: float, duration?: int, easing?: EasingCurve, onStart?: () => void, onEnd?: () => void): void
    /**
     * @param offset - suggested offset to set
     * @param duration - duration of the offset animation (150 by default)
     * @param easing - optional way in which a motion tween proceeds (EaseOut by default)
     * @param onStart - called when the animation has started
     * @param onEnd - called when the animation has reached the target value
     */
    scrollTo(offset: float, duration?: int, easing?: EasingCurve, onStart?: () => void, onEnd?: () => void): void
    /**
     * @param offset - suggested offset to set
     */
    stopScrolling(stopOffset?: float): void
}

export class ScrollAdapterBase implements ScrollAdapter {
    /**
     * Event called, when animation started.
     * @param deltaOffset - delta offset to animate from current offset
     */
    onAnimationStart?: (deltaOffset: float) => void

    /**
     * Event called, when animation ended.
     * @param offset - offset where animation stopped
     * */
    onAnimationEnds?: (offset: float) => void

    /**
     * Event called, when content offset changed.
     * @param scrollCondition - current scroll condition.
     */
    onOffsetChanged?: (scrollCondition: ScrollCondition) => void

    /** Event called after layout step for scrollable component */
    onLayout?: () => void

    /** A callback to compute delta offset when dragging out of the range. */
    onOverDrag?: (delta: float, dragAnimationState: DragAnimationState) => float

    /** Event called after user tries to scroll behind bounds. */
    onScrollBehindBounds?: () => void

    /**
     * State that stores current scroll offset in percents.
     */
    private _state: ScrollState
    get state(): float {
        return this._state.value
    } 
    /** Scroll delta in pixel by one wheel scrolling */
    scrollStep: float = 100
    /** Max velocity used to fling after pointer drag release, in pixels per millisecond (6f = 6000 px/s, between iOS flicks and the Android 8000 px/s cap) */
    maxScrollVelocity: float = 6f
    /** Current scroll direction */
    private _direction: Direction
    get direction(): Direction {
        return this._direction
    }

    private readonly autoScrollToEnd: boolean

    constructor(state: ScrollState, autoScrollToEnd: boolean = state.value === 1) {
        this.autoScrollToEnd = autoScrollToEnd
        this._state = state
        this._direction = Direction.Forward
        this._contentSize = mutableState(0f)
        this._viewSize = mutableState(0f)
        this._scrollAmount = mutableState(0f)
        this._behindBoundsOffsetState = mutableState(0f)
        this._animationState = animatedState(constAnimation(0.0), true)
        this._offsetToScroll = this.contentOffset
        this._scrollToIndexAsync = mutableState<long>(0)
        this._contentIndex = mutableState<long>(0)
        this._navigationRequest = mutableState<NavigationRequest|undefined>(undefined)
        this._scrollCondition = {
            offset: 0,
            contentSize: 0,
            index: 0,
            viewSize: 0,
            direction: Direction.Forward,
            animationState: DragAnimationState.None
        }
    }

    /**
     * Value, that represents current ScrollAdapter animation source (see {@link DragAnimationState})
     * @internal
     * */
    dragAnimationState: DragAnimationState = DragAnimationState.None

    /** Reusable ScrollCondition object updated in-place to avoid per-frame allocation. */
    private _scrollCondition: ScrollCondition

    /** State to run float/const animation and animate content offset. */
    private _animationState: AnimatedState<number>

    private _scrollAmount: MutableState<float>
    /**
     * Maximum content offset in pixels.
     */
    get scrollAmount(): float {
        return this._scrollAmount.value
    }

    private _requestedScrollAmount: float | undefined

    protected setScrollAmount(scrollAmount: float, setNow: boolean = false): void {
        this._requestedScrollAmount = scrollAmount
        if (setNow) {
            this._scrollAmount.value = this._requestedScrollAmount ?? scrollAmount
            return
        } else {
            scheduleCallback(() => {
                this._scrollAmount.value = this._requestedScrollAmount ?? scrollAmount
            })
        }
    }

    private _contentSize: MutableState<float>
    /**
     * Content size of scrollable component in pixels.
     */
    get contentSize(): float {
        return this._contentSize.value
    }

    set contentSize(value: float) {
        this._contentSize.value = value
    }

    private _viewSize: MutableState<float>
    /**
     * View size of scrollable component in pixels.
     */
    get viewSize(): float {
        return this._viewSize.value
    }

    set viewSize(size: float) {
        this._viewSize.value = size
    }

    /**
     * Method that layout uses to get adjusted content offset.
     * @param maxOffset - maximum content offset in pixels
     * @param adjustAnimation - adjust animation or not. Default - true.
     */
    getAdjustedOffset(maxOffset: float, adjustAnimation: boolean): float {
        maxOffset = maxOffset < 0 ? 0 : maxOffset
        let adjustedOffset = this.contentOffset
        const oldScrollAmount = this.scrollAmount
        if (oldScrollAmount !== maxOffset) {
            // set scrollAmount synchronously so ScrollBar visibility
            // is correct within the same frame
            this.setScrollAmount(maxOffset, true)
            if (oldScrollAmount > 0) {
                // preserve content offset
                let preservedOffset = adjustedOffset
                // @SuppressWarnings("implicit-truthiness")
                if (this._requestedContentOffset) {
                    preservedOffset = this._requestedContentOffset!
                }
                adjustedOffset = this.onAnimationChanged(preservedOffset, adjustAnimation, maxOffset)
                if (this.autoScrollToEnd && (this._offsetToScroll >= oldScrollAmount || this.state === 1f)) {
                    this.scrollTo(maxOffset)
                }
            } else {
                adjustedOffset = this.state * maxOffset
                if (this.autoScrollToEnd) {
                    this.scrollTo(maxOffset)
                }
            }
        }
        return adjustedOffset
    }

    /**
     * Additional offset behind content bounds [0...scrollAmount]. Together with {@link ScrollAdapter.state} info represent actual contentOffset
     * {@link ScrollAdapter.contentOffset}
     * */
    private _behindBoundsOffsetState: MutableState<float>

    /**
     * Current content offset in pixels.
     */
    get contentOffset(): float {
        return this.state * this.scrollAmount + this._behindBoundsOffsetState.value
    }

    private _contentIndex: MutableState<long>
    /**
     * Index of the top content item.
     * 
     * todo: add functional as in {@link LazyScrollable} (LazyItems)
     */
    get contentIndex(): long {
        return this._contentIndex.value
    }

    /** 
     * Defined in layout.
     * 
     * @internal 
     */
    set contentIndex(currentContentIndex: long) {
        if (currentContentIndex != this._contentIndex.value) {
            scheduleCallback(() => {
                this._contentIndex.value = currentContentIndex
            })
        }
    }

    /**
     * Current value of animating process.
     */
    get offsetAnimated(): float {
        return this._animationState.value.toFloat()
    }

    /**
     * Current status of animating process. If changed - update contentOffset.
     */
    get isAnimationChanged(): boolean {
        return this._animationState.modified
    }

    /**
     * Current status of animating process.
     */
    get isAnimationRunning(): boolean {
        return this._animationState.running
    }

    /**
     * Returns true if {@link state} value changed and scrollable component needs to be redrawn.
     */
    get isOffsetModified(): boolean {
        return this._state.modified
    }

    /**
     * Stores current request to update offset. Used in layout to correctly set new scrollAmount.
     */
    private _requestedContentOffset: float | undefined

    protected computeBehindBoundsOffset(requestedOffset: float, maxOffset: float = this.scrollAmount): float {
        return requestedOffset < 0 ? requestedOffset : Math.max(requestedOffset - maxOffset, 0).toFloat()
    }

    /**
     * Update contentOffset ({@link state} value)
     * @param contentOffset - new offset in pixels
     * @param preserveDirection - preserve scroll direction or not. Default - false
     * @param setNow - set offset instantly or create schedule callback.
     * This param could be true if method called from another schedule callback. default - false.
     */
    protected updateOffset(contentOffset: float, setNow: boolean = false): void {

        // separated: contentOffset and behindBoundsOffset
        const behindBoundsOffset = this.computeBehindBoundsOffset(contentOffset)

        contentOffset = contentOffset - behindBoundsOffset
        this._requestedContentOffset = contentOffset

        const updateState = () => {
            // @SuppressWarnings("implicit-truthiness")
            if (this._requestedContentOffset) {
                contentOffset = this._requestedContentOffset!
            }
            // set contentOffset
            let newStateValue = 0f
            // @SuppressWarnings("implicit-truthiness")
            if (!this.scrollAmount) {
                newStateValue = 0
                contentOffset = 0
            } else {
                newStateValue = contentOffset / this.scrollAmount
            }
            this._state.value = newStateValue
            // set behindBoundsOffset
            this._behindBoundsOffsetState.value = behindBoundsOffset

            this.sendOffsetChangedCallback(contentOffset, this.contentSize)
            if (!this.isAnimationRunning) {
                if (this.dragAnimationState != DragAnimationState.Drag) this.dragAnimationState = DragAnimationState.None
            }
        }

        if (setNow) {
            updateState()
        } else {
            scheduleCallback(updateState)
        }
    }

    protected sendOffsetChangedCallback(contentOffset: float, contentSize: float): void {
        const condition = this._scrollCondition
        condition.offset = contentOffset
        condition.contentSize = contentSize
        condition.index = this._contentIndex.value.toFloat()
        condition.viewSize = this.viewSize
        condition.direction = this.direction
        condition.animationState = this.dragAnimationState
        this.onOffsetChanged?.(condition)
    }

    /**
     * Force update offset.
     * @param contentOffset - new offset in pixels
     * @param forceDirection - scroll direction to set
     * @param stopAnimation - stop animation after force offset or not. Default - true
     * @param setNow - set offset instantly or create schedule callback.
     * This param could be true if method called from another schedule callback. default - false.
     */
    forceOffset(contentOffset: float, forceDirection?: Direction, stopAnimation: boolean = true, setNow: boolean = false): void {
        if (stopAnimation) {
            this.stopScrolling(contentOffset)
        }

        // directly change offset
        this.updateOffset(contentOffset, setNow)
        if (forceDirection != undefined) {
            this._direction = forceDirection
        }
    }

    /**
     * Current scrollTo() or animateScrollTo() target.
     */
    protected _offsetToScroll: float = 0

    /**
     * Scroll to specific offset.
     * @param offset - new offset in pixels
     */
    scrollTo(offset: float, duration: int = 150, easing: EasingCurve = Easing.EaseOut, onStart?: () => void, onEnd?: () => void): void {
        if (duration > 0) {
            this.animateScrollTo(offset, { duration, easing, onStart, onEnd })
        } else {
            this.scrollToImpl(offset, true)
        }
    }

    protected scrollToImpl(offset: float, onStartEvent: boolean = true): void {
        // TODO create smthing better with onStartEvent, used only in Lazy setOffsetWithRangeShift
        this._offsetToScroll = offset
        if (this.dragAnimationState == DragAnimationState.None) {
            this.dragAnimationState = DragAnimationState.Animate
        }
        this._animationState.animation = numberAnimation({
            duration: 0,
            onStart: onStartEvent ? () => {
                this.onAnimationStart?.(this.contentOffset - offset)
            } : undefined,
            onEnd: () => {
                this.onAnimationEnds?.(offset)
            }
        }, offset, offset)
    }

    /**
     * Scroll by specific offset delta
     * @param deltaOffset - offset delta in pixels
     */
    scrollBy(delta: float, duration?: int, easing?: EasingCurve, onStart?: () => void, onEnd?: () => void): void {
        let curOffset = this._animationState.modified
            ? this.offsetAnimated
            : this.contentOffset

        curOffset = clamp(curOffset, 0, this.scrollAmount).toFloat()
        this._offsetToScroll = curOffset + delta
        this.scrollTo(this._offsetToScroll, duration, easing, onStart, onEnd)
    }

    /**
     * Navigate to specific index.
     * 
     * todo: for now {@link ScrollAdapter} and {@link LazyScrollAdapter} handles {@link NavigationRequest} differently. Create better realization
     * 
     * @param index - index to navigate
     * @returns 
     */
    navigateIndex(index: long): Promise<NavigationResult> {
        this._navigationRequest.value = new NavigationRequest(index)
        return this._navigationRequest.value!.result()
    }

    protected _navigationRequest: MutableState<NavigationRequest | undefined>
    /** @internal */
    get navigationRequest(): NavigationRequest | undefined {
        return this._navigationRequest.value
    }
    /** @internal */
    resolveNavigationRequest(bounds?: Rect): void {
        this._navigationRequest.value?.resolve({ success: bounds !== undefined, bounds: bounds })
        scheduleCallback(() => {
            this._navigationRequest.value = undefined
        })
    }

    /**
     * Reset and stop animation.
     * @param stopOffset - specific offset to stop at
     */
    stopScrolling(stopOffset?: float): void {
        let offset = stopOffset != undefined
            ? stopOffset
            : this._animationState.modified
                ? this.offsetAnimated
                : this.contentOffset

        offset = clamp(offset, 0, this.scrollAmount).toFloat()
        this._offsetToScroll = offset
        if (this.dragAnimationState == DragAnimationState.None) {
            this.dragAnimationState = DragAnimationState.Animate
        }
        const onEndEvent = this._animationState.running
        this._animationState.animation = numberAnimation({
            duration: 0,
            onEnd: () => {
                if (onEndEvent) {
                    this.onAnimationEnds?.(offset)
                }
            }
        }, offset, offset)
    }

    /**
     * FOR ARKUI!
     *
     * Index to force scroll (in layout, async)
     * @internal
     */
    _indexToScrollAsync?: long

    /**
     * State to track request to scroll to index in layout (async)
     */
    private _scrollToIndexAsync: MutableState<long>

    /**
     * FOR ARKUI !
     *
     * Scroll to specific content index
     * @param index - index to scroll
     */
    scrollToIndex(index: long): void {
        this._indexToScrollAsync = index
        scheduleCallback(() => {
            this._scrollToIndexAsync.value++
        })
    }

    private isCorrectScroll(offsetToScroll: float): boolean {
        if (offsetToScroll > this.scrollAmount) {
            if (this.contentOffset < this.scrollAmount) {
                return true
            } else return false
        }
        if (offsetToScroll < 0) {
            if (this.contentOffset > 0) {
                return true
            } else return false
        }
        return true
    }

    /**
     * Animate scroll to specific offset.
     * @param offset - new offset in pixels
     * @param animation - animation params
     * @param scrollFrom - offset to animate scroll from
     */
    animateScrollTo(offset: float, animation?: AnimationOptions, scrollFrom?: float): void {
        this.animateScrollLocal(offset, animation, scrollFrom)
    }

    /**
     * Animate scroll to an offset in the current (active range) coordinate
     * space. Lazy adapters convert their entire-content targets to local
     * offsets before coming here; internal callers that operate on window
     * coordinates (overdrag elimination) use this entry point directly.
     */
    protected animateScrollLocal(offset: float, animation?: AnimationOptions, scrollFrom?: float): void {
        this._offsetToScroll = offset
        scrollFrom = scrollFrom != undefined ? scrollFrom
            : this._animationState.running ? this.offsetAnimated
                : this.contentOffset

        if (this.dragAnimationState == DragAnimationState.None) {
            this.dragAnimationState = DragAnimationState.Animate
        }
        this._animationState.animation = numberAnimation(
            {
                duration: animation?.duration ?? 150,
                easing: animation?.easing ?? Easing.EaseOut,
                onStart: () => {
                    animation?.onStart?.()
                    if (this.isCorrectScroll(offset)) { // ?????
                        this.onAnimationStart?.(this.contentOffset - offset)
                    }
                },
                onEnd: () => {
                    animation?.onEnd?.()
                    this.onAnimationEnds?.(offset)
                    this.node?.markScrollDirty()
                }
            },
            this._offsetToScroll,
            scrollFrom
        )
    }

    /**
     * Method to return back offsetAnimated to [0...scrollAmount] and eliminate overscroll. Called when PointerDrag ends ({@link ScrollAdapter.onDragEnd})
     * or during long PointerDrag pause ({@link ScrollAdapter.onPointerDrag}).
     * @returns elinimated overscroll or not
     */
    private eliminateOverDrag(): boolean {
        if (this.onOverDrag) {
            const target = this.offsetAnimated > this.scrollAmount ? this.scrollAmount : 0.0f
            // settle-back time grows with the overscroll amount
            const duration = clamp(Math.abs(this.offsetAnimated - target) * 2.5 + 150, 250, 550).toInt()
            this.animateScrollLocal(target, {
                duration: duration, easing: Easing.cubicBezier(0.33, 1, 0.68, 1), onStart: () => {
                    this.dragAnimationState = DragAnimationState.Restore
                }
            }, this.offsetAnimated)
            return true
        }
        return false
    }

    /**
     * Handler for animation changes. Updates {@link state} value (contentOffset)
     * @param offsetAnimated - new offset in pixels
     * @param adjustAnimation - stop animation to fit in (0 < ... < maxOffset) or not.
     * @param maxOffset - upper limit to adjust new offset. Default - no limit
     */
    onAnimationChanged(offsetAnimated: float, adjustAnimation?: boolean, maxOffset?: float): float {
        maxOffset = maxOffset != undefined ? maxOffset : this.scrollAmount
        let newOffset = offsetAnimated
        // handle overscroll
        const behindBoundsOffset = this.computeBehindBoundsOffset(newOffset, maxOffset)
        // @SuppressWarnings("implicit-truthiness")
        if (behindBoundsOffset) {
            const onOverDrag = (this.dragAnimationState == DragAnimationState.Drag || this.dragAnimationState == DragAnimationState.Restore) 
                ? this.onOverDrag 
                : undefined
            const overScrollDelta = onOverDrag?.(behindBoundsOffset, this.dragAnimationState)
            // @SuppressWarnings("implicit-truthiness")
            if (overScrollDelta) {
                newOffset = newOffset - behindBoundsOffset + overScrollDelta
            } else {
                newOffset = newOffset > maxOffset ? maxOffset
                    : newOffset < 0 ? 0
                        : newOffset

                adjustAnimation = adjustAnimation != undefined ? adjustAnimation
                    : this.onOverDrag ? false : true
                if (adjustAnimation) {
                    this.stopScrolling(newOffset)
                }
            }

            this.onScrollBehindBounds?.()
        }

        if (!nearEqual(offsetAnimated, this.contentOffset)) {
            this._direction = stronglyLess(offsetAnimated, this.contentOffset)
                ? Direction.Backward
                : Direction.Forward
        }

        // set new offset
        if (!nearEqual(newOffset, this.contentOffset) || maxOffset != this.scrollAmount) {
            this.updateOffset(newOffset)
        }

        return newOffset
    }

    /**
     * Content offset when drag started.
     */
    protected _initialDragOffset: float = 0
    /**
     * Variables to track pointer drag process and change animation for smooth scrolling
     */
    private _dragInitialPosition: float | undefined = undefined
    private _dragCurrentPosition: float | undefined = undefined
    private readonly _velocityTracker: VelocityTracker = new VelocityTracker()

    /**
     * Handler on pointer drag process End
     */
    onDragEnd(): void {
        // if pointer drag caused overdrag - eliminate it
        if (this.offsetAnimated > this.scrollAmount || this.offsetAnimated < 0) {
            if (this.eliminateOverDrag()) return
        }

        // estimate release velocity over the last ~120ms of movement like platform
        // velocity trackers (iOS/Android): secant over the window, not an EMA
        const velocity = this._velocityTracker.releaseVelocity()

        // amplify flicks: boost factor grows smoothly from 1x at |v| <= 1 px/ms
        // to 2x at |v| >= 3 px/ms, so fast flicks fly further while the
        // curve stays continuous (no jump around a single threshold)
        const boost = 1 + smoothstep(1, 3, Math.abs(velocity))
        const flingVelocity = clamp(
            velocity * boost,
            -this.maxScrollVelocity,
            this.maxScrollVelocity
        ).toFloat()

        // FLING_MIN_VELOCITY is a threshold, not a floor: a still or slow
        // release leaves the content where the finger left it
        const speed = this._velocityTracker.sampled ? Math.abs(flingVelocity) : 0.0f
        if (speed < FLING_MIN_VELOCITY) {
            this.dragAnimationState = DragAnimationState.None
            this.onAnimationEnds?.(this.contentOffset)
            return
        }

        // exponential deceleration (UIScrollView decelerationRate.normal):
        // distance = v * tau, duration ends exactly when the speed drops to FLING_MIN_VELOCITY
        const distance = speed * FLING_TIME_CONSTANT_MS
        // fling follows the velocity sign, not the last event's delta — which
        // flips arbitrarily at the end of a slow drag (finger tremor)
        const directionSign = (velocity > 0 ? Direction.Backward : Direction.Forward).valueOf().toFloat()
        const offsetToScroll = (this._offsetToScroll + distance * directionSign).toFloat()
        const duration = clamp(
            FLING_TIME_CONSTANT_MS * Math.log(speed / FLING_MIN_VELOCITY),
            700,
            3000
        ).toInt()
        // run fling animation
        this._animationState.animation = numberAnimation(
            {
                duration: duration,
                easing: exponentialDecayEasing(FLING_TIME_CONSTANT_MS / duration),
                onStart: () => {
                    this.dragAnimationState = DragAnimationState.Fling
                    this.onAnimationStart?.(this.contentOffset - offsetToScroll)
                },
                onEnd: () => {
                    this.onAnimationEnds?.(this.contentOffset)
                }
            },
            offsetToScroll,
            this._offsetToScroll
        )
        this._offsetToScroll = offsetToScroll
    }

    private node: ComponentNode | undefined = undefined

    @memo
    bindToCurrentComponent(): void {
        const node = ComponentNode.byContext('ScrollAdapter.bindToCurrentComponent')
        this.onScrollBehindBounds = () => {
            node.markScrollDirty()
        }
        if (this.node) console.log("bind scroll adapter to " + (this.node == node ? "the same" : "another") + " component")
        this.node = node
        // relayout/redraw if state is modified without revalidating UI tree
        const geometryScope = rememberControlledScope(() => node.markScrollDirty())
        geometryScope.enter()
        this.contentOffset
        this._scrollToIndexAsync.value
        geometryScope.leave()
        // relayout/redraw if new navigation request is set
        const navigationScope = rememberControlledScope(() => this.navigationRequest ? node.markGeometryDirty() : undefined)
        navigationScope.enter()
        this.navigationRequest
        navigationScope.leave()
    }

    /**
     * Invoked when the pointer was pressed.
     * @param timestamp - an event timestamp
     * @param position - a pointer position where it was pressed
     * @return `true` if the corresponding event should be consumed
     * @internal
     */
    onPointerDown(timestamp: long, position: float): boolean {
        if (this.scrollAmount <= 0) return false
        this._dragInitialPosition = position
        this.dragAnimationState = DragAnimationState.Animate
        this.stopScrolling()
        this._initialDragOffset = this.contentOffset
        this._velocityTracker.reset()
        return true
    }

    /**
     * Invoked when the pointer was dragged.
     * @param timestamp - an event timestamp
     * @param position - a pointer position where it was dragged
     * @return `true` if the corresponding event should be consumed
     * @internal
     */
    onPointerDrag(timestamp: long, position: float): boolean {
        const initial = this._dragInitialPosition
        if (initial === undefined) return false

        const delta = position - (this._dragCurrentPosition ?? initial)
        if (delta == 0) return false
        this._dragCurrentPosition = position
        this._velocityTracker.addSample(timestamp, position)

        this.dragAnimationState = DragAnimationState.Drag
        this.scrollTo(this._initialDragOffset + initial - position, 0)

        // @SuppressWarnings("implicit-truthiness")
        const consume = !(!this._behindBoundsOffsetState.value && (this.offsetAnimated > this.scrollAmount || this.offsetAnimated < 0))
        return consume
    }

    /**
     * Invoked when the pointer was released.
     * @return `true` if the corresponding event should be consumed
     * @internal
     */
    onPointerUp(): boolean {
        if (this._dragCurrentPosition != undefined) {
            this._dragCurrentPosition = undefined
            this.onDragEnd()
        }
        if (this._dragInitialPosition != undefined) {
            this._dragInitialPosition = undefined
            return true
        }
        return false
    }

    /**
     * Invoked when the component was scrolled externally.
     * @param delta - an offset change using a mouse wheel or other tracking device
     * @return `true` if the corresponding event should be consumed
     * @internal
     */
    onPointerScroll(delta: float): boolean {
        delta = Math.round(this.scrollStep * delta / 100).toFloat()
        if (delta == 0) return false

        this.dragAnimationState = DragAnimationState.Wheel
        //this.stopScrolling()
        const consume = delta < 0 ? this._offsetToScroll > 0 : this._offsetToScroll < this.scrollAmount
        if (-100 < delta && delta < 100) {
            this.scrollBy(delta, 0)
        } else {
            this.scrollBy(delta, 200, WHEEL_SCROLL_EASING)
        }
        return consume
    }
}

export function createScrollAdapter(initialOffset?: float, autoScrollToEnd?: boolean): ScrollAdapter {
    if (initialOffset === undefined) initialOffset = autoScrollToEnd === true ? 1f: 0f
    return new ScrollAdapterBase(createScrollState(initialOffset), autoScrollToEnd)
}

@memo
export function rememberScrollAdapter(initialOffset?: float, autoScrollToEnd?: boolean): ScrollAdapter {
    return remember(() => createScrollAdapter(initialOffset, autoScrollToEnd))
}

@memo
export function rememberScrollAdapterWith(state: ScrollState): ScrollAdapter {
    return remember(() => new ScrollAdapterBase(state))
}

@memo
export function UseScrollAdapter(adapter: ScrollAdapter, orientation: Orientation): void {
    UseStyle({ clippable: true, hoverable: true, focusable: true })

    adapter.bindToCurrentComponent()

    // handle pointer interactions (register always, even when scrollAmount
    // is 0 initially — layout will set it after the first frame)
    UseDragSupport(adapter, orientation)
    UseWheelSupport(adapter, orientation)

    // handle keyboard scroll
    const page: float = adapter.viewSize > 0 ? adapter.viewSize : 300.0f
    const step: float = 60.0f
    UseStyle({
        onKeyDown: (event: KeyboardEvent): void => {
            if (orientation === Orientation.Vertical) {
                if (event.key == Key.PageDown) {
                    adapter.scrollBy(page)
                    event.consume()
                } else if (event.key == Key.PageUp) {
                    adapter.scrollBy(-page)
                    event.consume()
                } else if (event.key == Key.Down) {
                    adapter.scrollBy(step)
                    event.consume()
                } else if (event.key == Key.Up) {
                    adapter.scrollBy(-step)
                    event.consume()
                } else if (event.key == Key.Home) {
                    adapter.scrollTo(0)
                    event.consume()
                } else if (event.key == Key.End) {
                    adapter.scrollTo(adapter.scrollAmount)
                    event.consume()
                }
            } else {
                if (event.key == Key.PageDown) {
                    adapter.scrollBy(page)
                    event.consume()
                } else if (event.key == Key.PageUp) {
                    adapter.scrollBy(-page)
                    event.consume()
                } else if (event.key == Key.Right) {
                    adapter.scrollBy(step)
                    event.consume()
                } else if (event.key == Key.Left) {
                    adapter.scrollBy(-step)
                    event.consume()
                } else if (event.key == Key.Home) {
                    adapter.scrollTo(0)
                    event.consume()
                } else if (event.key == Key.End) {
                    adapter.scrollTo(adapter.scrollAmount)
                    event.consume()
                }
            }
        }
    })

    // if animation changed through time
    if (adapter.isAnimationChanged) {
        scheduleCallback(() => {
            adapter.onAnimationChanged(adapter.offsetAnimated)
        })
    }
}
