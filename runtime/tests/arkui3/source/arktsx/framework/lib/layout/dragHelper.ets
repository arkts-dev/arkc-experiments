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
import { Orientation } from "./policy"
import { UseStyle } from "../components/component"
import { clamp, lerp } from '../utils'
import {
    AnimatedState,
    Easing,
    EasingCurve,
    MutableState,
    animatedState,
    animation,
    constAnimation,
    contextLocal,
    mutableState,
    remember,
    rememberMutableState,
} from "arkui.incremental.runtime"
import {
    Platform,
    PointerEvent,
    getTimestamp,
} from "arktsx.graphics"
import { InternalNamedStates } from "../utils/names"
import { SelectionContext } from "../selection/selectionContext"

const MIN: float = -(Float.MAX_SAFE_INTEGER - 1)
const MAX: float = Float.MAX_SAFE_INTEGER

/**
 * Time constant of the fling deceleration, ms. Matches UIScrollView decelerationRate.normal
 * (0.998 per ms => tau = 1 / -ln(0.998) ~= 500): a 1000px/s fling travels ~500px.
 */
export const FLING_TIME_CONSTANT_MS: number = 500
/** Release velocity below this value (px/ms ~= 30px/s) does not start a fling. */
export const FLING_MIN_VELOCITY: number = 0.03
/** History window of the release-velocity estimate, ms (as on iOS/Android velocity trackers). */
export const VELOCITY_WINDOW_MS: number = 120
/** Time constant of the velocity decay when the pointer stalls before release, ms. */
export const VELOCITY_STALL_MS: number = 60
/**
 * Grace period of the stall decay, ms: a pointer-up lags the last move by input
 * latency, and only a real stall (not delivery latency) should decay the velocity.
 */
export const VELOCITY_STALL_GRACE_MS: number = 100
/** Pointer samples kept for the velocity estimate (covers VELOCITY_WINDOW_MS at 250Hz input). */
const VELOCITY_HISTORY_CAPACITY: int = 32

/**
 * Easing curve of a normalized exponential decay (1 - e^(-t / tau)) matching the fling physics.
 * Unlike ViscousFluid it keeps the animated speed continuous with the release velocity of the gesture.
 * @param normalizedTimeConstant - fling time constant normalized by the animation duration
 */
export function exponentialDecayEasing(normalizedTimeConstant: number): EasingCurve {
    const norm = 1 - Math.exp(-1 / normalizedTimeConstant)
    return (t: number): number => (1 - Math.exp(-t / normalizedTimeConstant)) / norm
}

/** Material emphasized decelerate: high initial slope makes retargeted wheel steps feel responsive. */
export const WHEEL_SCROLL_EASING: EasingCurve = Easing.cubicBezier(0.05, 0.7, 0.1, 1)

/**
 * Estimates the release velocity of a pointer drag the way platform velocity
 * trackers (iOS / Android) do: a secant over the last {@link VELOCITY_WINDOW_MS}
 * of movement instead of an exponential average, so a short accelerating flick
 * is not underestimated by smoothing lag and a hesitation right after touch-down
 * does not dilute the estimate (it falls out of the window).
 */
export class VelocityTracker {
    private readonly times: Float64Array = new Float64Array(VELOCITY_HISTORY_CAPACITY)
    private readonly positions: Float64Array = new Float64Array(VELOCITY_HISTORY_CAPACITY)
    private head: int = 0
    private count: int = 0

    /** `true` if at least two samples with distinct timestamps were collected. */
    get sampled(): boolean {
        return this.count >= 2
    }

    /** Discards the collected history (on pointer down). */
    reset(): void {
        this.head = 0
        this.count = 0
    }

    /**
     * Adds a pointer-move sample. Events coalesced into the same delivery
     * timestamp overwrite the previous position, so the secant stays correct.
     */
    addSample(timestamp: long, position: float): void {
        const capacity = this.times.length
        const newest = (this.head + capacity - 1) % capacity
        if (this.count > 0 && this.times[newest] == timestamp.toDouble()) {
            this.positions[newest] = position.toDouble()
            return
        }
        this.times[this.head] = timestamp.toDouble()
        this.positions[this.head] = position.toDouble()
        this.head = (this.head + 1) % capacity
        if (this.count < capacity) {
            this.count++
        }
    }

    /**
     * Velocity over the last {@link VELOCITY_WINDOW_MS} of movement in px/ms.
     * Decays exponentially if the pointer stalled before release (past
     * {@link VELOCITY_STALL_GRACE_MS} of inactivity).
     */
    releaseVelocity(): float {
        if (this.count < 2) return 0f
        const capacity = this.times.length
        const newest = (this.head + capacity - 1) % capacity
        const newestTime = this.times[newest]
        let anchor = newest
        for (let i = 1; i < this.count; i++) {
            const index = (newest + capacity - i) % capacity
            anchor = index
            if (newestTime - this.times[index] >= VELOCITY_WINDOW_MS) break
        }
        const timeSpan = newestTime - this.times[anchor]
        if (timeSpan <= 0) return 0f
        const velocity = (this.positions[newest] - this.positions[anchor]) / timeSpan
        const stallMs = getTimestamp().toDouble() - newestTime
        return (stallMs > VELOCITY_STALL_GRACE_MS
            ? velocity * Math.exp(-(stallMs - VELOCITY_STALL_GRACE_MS) / VELOCITY_STALL_MS)
            : velocity).toFloat()
    }
}

function getFiniteNumber(value: float, valueDefault: float): float {
    return MIN <= value && value <= MAX ? value : valueDefault
}

/** Represents a state of a drag animation. */
export enum DragAnimationState {
    /** no animation */
    None,
    /** no animation because the offset is changing manually */
    Drag,
    /** fling animation based on a drag velocity */
    Fling,
    /** animation to restore offset after over drag */
    Restore,
    /** animation requested by mouse wheel or trackpad */
    Wheel,
    /** animation requested externally */
    Animate,
}

/** Supports dragging out of the range. */
export interface OverDragSupport {
    /**
     * A callback to compute delta offset when dragging out of the range.
     * @param delta - negative value indicates how much the offset is below the minimal offset;
     *                positive value indicates how much the offset is above the maximal offset
     * @return custom replacement for the given delta (0 by default)
     * @internal
     */
    // @SuppressWarnings("optional-interface-property")
    onOverDrag?: (delta: float, dragAnimationState: DragAnimationState) => float
}

/** Supports dragging. */
export interface DragSupport {
    /**
     * Invoked when the pointer was pressed.
     * @param timestamp - an event timestamp
     * @param position - a pointer position where it was pressed
     * @return `true` if the corresponding event should be consumed
     * @internal
     */
    onPointerDown(timestamp: long, position: float): boolean
    /**
     * Invoked when the pointer was dragged.
     * @param timestamp - an event timestamp
     * @param position - a pointer position where it was dragged
     * @return `true` if the corresponding event should be consumed
     * @internal
     */
    onPointerDrag(timestamp: long, position: float): boolean
    /**
     * Invoked when the pointer was released.
     * @return `true` if the corresponding event should be consumed
     * @internal
     */
    onPointerUp(): boolean
}

/** Supports wheel scrolling. */
export interface WheelSupport {
    /**
     * Invoked when the component was scrolled externally.
     * @param delta - an offset change using a mouse wheel or other tracking device
     * @return `true` if the corresponding event should be consumed
     * @internal
     */
    onPointerScroll(delta: float): boolean
}

/** Simplifies to add smooth dragging to any component. */
export class DragHelper implements OverDragSupport, DragSupport, WheelSupport {
    /**
     * A callback to invoke when the animation starts.
     * @param state - a state of drag animation which is started
     * @param delta - a delta offset used to start the animation
     */
    onAnimationStart?: (state: DragAnimationState, delta: float) => void

    /**
     * A callback to invoke when the animation ends.
     * @param state - a state of drag animation which is ended
     * @param offset - an offset where the animation is ended
     */
    onAnimationEnd?: (state: DragAnimationState, offset: float) => void

    /** A callback to compute delta offset when dragging out of the range. */
    onOverDrag?: (delta: float, dragAnimationState: DragAnimationState) => float

    private readonly animationState: MutableState<DragAnimationState>
    private readonly animatedOffset: AnimatedState<number>
    private readonly minOffset: MutableState<float>
    private readonly maxOffset: MutableState<float>
    private initialOffset: float = 0
    private initialPosition: float | undefined = undefined
    private currentPosition: float | undefined = undefined
    private readonly velocityTracker: VelocityTracker = new VelocityTracker()
    private wheelScrollOffset: float | undefined = undefined

    /**
     * @param offset - suggested offset (automatically clamps to the specified range)
     * @param min - minimal offset (Number.MIN_SAFE_INTEGER by default)
     * @param max - maximal offset (Number.MAX_SAFE_INTEGER by default)
     */
    constructor(offset: float = 0, min: float = MIN, max: float = MAX) {
        offset = getFiniteNumber(offset, 0)
        min = getFiniteNumber(min, MIN)
        max = getFiniteNumber(max, MAX)
        if (min > max) {
            const swap = min
            min = max
            max = swap
        }
        this.minOffset = mutableState(min)
        this.maxOffset = mutableState(max)
        this.animationState = mutableState(DragAnimationState.None)
        this.animatedOffset = animatedState(constAnimation(clamp(offset, min, max)), true)
    }

    /** Returns a state of drag animation. */
    get state(): DragAnimationState {
        return this.animationState.value
    }

    /** Returns current offset. */
    get offset(): float {
        return this.animatedOffset.value.toFloat()
    }

    /** Returns relative position in [0..1] or NaN for infinitive drag range. */
    get position(): float {
        const min = this.minOffset.value
        const max = this.maxOffset.value
        const result = min == max ? 0 : MIN < min && max < MAX ? clamp((this.offset - min) / (max - min), 0, 1) : NaN
        // @SuppressWarnings("union-call")
        return result.toFloat()
    }

    /** Returns minimal offset. */
    get min(): float {
        return this.minOffset.value
    }

    /** Sets minimal offset. */
    set min(offset: float) {
        this.minOffset.value = clamp(offset, MIN, this.max).toFloat()
    }

    /** Returns maximal offset. */
    get max(): float {
        return this.maxOffset.value
    }

    /** Sets maximal offset. */
    set max(offset: float) {
        this.maxOffset.value = clamp(offset, this.min, MAX).toFloat()
    }

    /**
     * @param position - suggested relative position to set
     * @param duration - duration of the offset animation (150 by default)
     * @param easing - optional way in which a motion tween proceeds (EaseOut by default)
     * @param onStart - called when the animation has started
     * @param onEnd - called when the animation has reached the target value
     * @return `false` if animation cannot be started
     */
    animateAt(position: float, duration?: int, easing?: EasingCurve, onStart?: () => void, onEnd?: () => void): boolean {
        const min = this.minOffset.value
        const max = this.maxOffset.value
        return MIN < min && max < MAX
            ? this.animateTo(position * (max - min) + min, duration, easing, onStart, onEnd)
            : false
    }

    /**
     * @param delta - suggested change for the current offset
     * @param duration - duration of the offset animation (150 by default)
     * @param easing - optional way in which a motion tween proceeds (EaseOut by default)
     * @param onStart - called when the animation has started
     * @param onEnd - called when the animation has reached the target value
     * @return `false` if animation cannot be started
     */
    animateBy(delta: float, duration?: int, easing?: EasingCurve, onStart?: () => void, onEnd?: () => void): boolean {
        return this.animateTo(this.offset + delta, duration, easing, onStart, onEnd)
    }

    /**
     * @param offset - suggested offset to set
     * @param duration - duration of the offset animation (150 by default)
     * @param easing - optional way in which a motion tween proceeds (EaseOut by default)
     * @param onStart - called when the animation has started
     * @param onEnd - called when the animation has reached the target value
     * @return `false` if animation cannot be started
     */
    animateTo(offset: float, duration?: int, easing?: EasingCurve, onStart?: () => void, onEnd?: () => void): boolean {
        if (isNaN(offset) || this.state == DragAnimationState.Drag) return false // animation is prohibited while dragging
        this.animationState.value = DragAnimationState.Animate
        this.animate(this.offset, clamp(offset, this.min, this.max).toFloat(), duration, easing, onStart, onEnd)
        return true
    }

    private animate(from: float, to: float, duration: int = 150, easing: EasingCurve = Easing.EaseOut, onStart?: () => void, onEnd?: () => void): void {
        this.wheelScrollOffset = this.state == DragAnimationState.Wheel ? to : undefined // increase wheel destination even if it scrolls now
        this.animatedOffset.animation = animation({
            duration: duration,
            easing: easing,
            onStart: () => {
                this.onAnimationStart?.(this.state, to - from)
                onStart?.()
            },
            onEnd: () => {
                onEnd?.()
                this.validate(this.offset)
            }
        }, (weight: number) => {
            const offset = Math.round(lerp(weight, from, to) * 10) / 10
            return this.state == DragAnimationState.Restore
                ? clamp(offset, MIN, MAX)
                : clamp(offset, this.min, this.max)
        })
    }

    private validate(offset: float, velocity?: float): void {
        this.onAnimationEnd?.(this.state, offset)
        this.wheelScrollOffset = undefined // reset wheel destination
        if (offset < this.min) {
            this.animationState.value = DragAnimationState.Restore
            this.animateRestore(offset, this.min)
        } else if (offset > this.max) {
            this.animationState.value = DragAnimationState.Restore
            this.animateRestore(offset, this.max)
        } else {
            const speed = velocity != undefined ? Math.abs(velocity) : 0.0f
            if (speed < FLING_MIN_VELOCITY || !this.velocityTracker.sampled) {
                this.animationState.value = DragAnimationState.None
            } else {
                // exponential deceleration: distance = v * tau, duration ends when speed drops to FLING_MIN_VELOCITY
                this.animationState.value = DragAnimationState.Fling
                const distance = speed * FLING_TIME_CONSTANT_MS
                const duration = clamp(
                    FLING_TIME_CONSTANT_MS * Math.log(speed / FLING_MIN_VELOCITY),
                    700,
                    3000
                ).toInt()
                const direction = velocity! > 0 ? -1 : 1
                this.animate(offset, (offset + direction * distance).toFloat(), duration, exponentialDecayEasing(FLING_TIME_CONSTANT_MS / duration))
            }
        }
    }

    private animateRestore(offset: float, bound: float): void {
        // settle-back time grows with the overscroll amount
        const duration = clamp(Math.abs(offset - bound) * 2.5 + 150, 250, 550).toInt()
        this.animate(offset, bound, duration, Easing.cubicBezier(0.33, 1, 0.68, 1))
    }

    private getOverDragOffset(offset: float): float {
        const onOverDrag = this.onOverDrag
        if (offset < this.min) return onOverDrag ? onOverDrag(offset - this.min, this.state) + this.min : this.min
        if (offset > this.max) return onOverDrag ? onOverDrag(offset - this.max, this.state) + this.max : this.max
        return offset
    }

    /**
     * Invoked when the component was scrolled externally.
     * @param delta - an offset change using a mouse wheel or other tracking device
     * @return `true` if the corresponding event should be consumed
     * @internal
     */
    onPointerScroll(delta: float): boolean {
        if (this.state == DragAnimationState.Drag) return true // wheel scrolling is prohibited while dragging
        const offset = this.offset
        if ((delta >= 0 || offset <= this.min) && (delta <= 0 || offset >= this.max)) return false // nothing to scroll
        this.animationState.value = DragAnimationState.Wheel
        this.animate(offset, delta + (this.wheelScrollOffset ?? offset), -100 < delta && delta < 100 ? 0 : 200, WHEEL_SCROLL_EASING)
        return true
    }

    /**
     * Invoked when the pointer was pressed.
     * @param timestamp - an event timestamp
     * @param position - a pointer position where it was pressed
     * @return `true` if the corresponding event should be consumed
     * @internal
     */
    onPointerDown(timestamp: long, position: float): boolean {
        const offset = this.offset
        if (this.state != DragAnimationState.None) this.onAnimationEnd?.(this.state, offset)
        this.initialOffset = offset
        this.initialPosition = position
        this.velocityTracker.reset()
        this.wheelScrollOffset = undefined
        this.animationState.value = DragAnimationState.Drag
        this.animatedOffset.animation = constAnimation(this.getOverDragOffset(offset).toDouble())
        this.onAnimationStart?.(DragAnimationState.Drag, 0)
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
        const initialPosition: float | undefined = this.initialPosition
        if (initialPosition != undefined) {
            const delta = position - (this.currentPosition ?? initialPosition)
            if (delta != 0) {
                this.currentPosition = position
                this.velocityTracker.addSample(timestamp, position)
                const offset = this.getOverDragOffset(this.initialOffset + initialPosition - position)
                if (this.offset != offset) this.animatedOffset.animation = constAnimation(offset.toDouble())
            }
            return true
        }
        return false
    }

    /**
     * Invoked when the pointer was released.
     * @return `true` if the corresponding event should be consumed
     * @internal
     */
    onPointerUp(): boolean {
        if (this.currentPosition != undefined) {
            this.currentPosition = undefined
        }
        if (this.initialPosition != undefined) {
            this.initialPosition = undefined
            this.validate(this.offset, clamp(this.velocityTracker.releaseVelocity(), -6, 6).toFloat())
            return true
        }
        return false
    }
}

@memo
export function rememberDragHelper(): DragHelper {
    return remember(() => new DragHelper())
}

@memo
export function UseOverDrag(drag: OverDragSupport, delta: float = 32): void {
    const max = Math.abs(delta)
    drag.onOverDrag = (delta: float) => clamp(delta, -max, max).toFloat()
}

const SCROLL_THRESHOLD_DESKTOP = 15
const SCROLL_THRESHOLD_MOBILE = 24

function scrollThreshold(): number {
    return Platform.isMobile()
        ? SCROLL_THRESHOLD_MOBILE
        : SCROLL_THRESHOLD_DESKTOP
}

/**
 * Attaches drag listeners to the context component with the specified orientation.
 * Inside a Selectable area, scroll only activates after the drag exceeds a threshold,
 * allowing small drags to be used for text selection.
 * @param drag - an object that supports dragging
 * @param orientation - orientation of a draggable content
 */
@memo
export function UseDragSupport(drag: DragSupport, orientation: Orientation): void {
    const selectionCtx = contextLocal<SelectionContext>(InternalNamedStates.SELECTION_CONTEXT)
    const startEvent = rememberMutableState<PointerEvent | undefined>(undefined)
    UseStyle({
        onPointerDown: (event: PointerEvent) => {
            const selection = selectionCtx?.value
            // @SuppressWarnings("implicit-truthiness")
            if (selection && selection.selectable) {
                startEvent.value = event
                return
            }
            const position = (orientation == Orientation.Horizontal) ? event.x : event.y
            if (drag.onPointerDown(event.timestamp, position.toFloat())) event.consume()
        },
        onPointerDrag: (event: PointerEvent) => {
            const position = (orientation == Orientation.Horizontal) ? event.x : event.y
            const start = startEvent.value
            if (start) {
                const startPos = (orientation == Orientation.Horizontal) ? start.x : start.y
                const selection = selectionCtx?.value
                // @SuppressWarnings("implicit-truthiness")
                if (selection && selection.selectable) {
                    if (Math.abs(position - startPos) <= scrollThreshold()) return
                    if (!selection.scrollClaimed) selection.claimScroll()
                    event.consume()
                }
                drag.onPointerDown(start.timestamp, startPos.toFloat())
                startEvent.value = undefined
            }
            if (drag.onPointerDrag(event.timestamp, position.toFloat())) event.consume()
        },
        onPointerUp: (event: PointerEvent) => {
            if (startEvent.value) {
                startEvent.value = undefined
                return
            }
            if (drag.onPointerUp()) event.consume()
        },
    })
}

/**
 * Attaches drag listeners to the context component.
 * @param dragX - an object that supports horizontal dragging
 * @param dragY - an object that supports vertical dragging
*/
@memo
export function UseDragSupport2D(dragX: DragSupport, dragY: DragSupport): void {
    const selectionCtx = contextLocal<SelectionContext>(InternalNamedStates.SELECTION_CONTEXT)
    const startEvent = rememberMutableState<PointerEvent | undefined>(undefined)
    UseStyle({
        onPointerDown: (event: PointerEvent) => {
            const selection = selectionCtx?.value
            // @SuppressWarnings("implicit-truthiness")
            if (selection && selection.selectable) {
                startEvent.value = event
                return
            }
            if (dragX.onPointerDown(event.timestamp, event.x.toFloat())) event.consume()
            if (dragY.onPointerDown(event.timestamp, event.y.toFloat())) event.consume()
        },
        onPointerDrag: (event: PointerEvent) => {
            const start = startEvent.value
            if (start) {
                const selection = selectionCtx?.value
                // @SuppressWarnings("implicit-truthiness")
                if (selection && selection.selectable) {
                    const dx = event.x - start.x
                    const dy = event.y - start.y
                    if (Math.sqrt(dx * dx + dy * dy) <= scrollThreshold()) return
                    if (!selection.scrollClaimed) selection.claimScroll()
                    event.consume()
                }
                dragX.onPointerDown(start.timestamp, start.x.toFloat())
                dragY.onPointerDown(start.timestamp, start.y.toFloat())
                startEvent.value = undefined
            }
            if (dragX.onPointerDrag(event.timestamp, event.x.toFloat())) event.consume()
            if (dragY.onPointerDrag(event.timestamp, event.y.toFloat())) event.consume()
        },
        onPointerUp: (event: PointerEvent) => {
            if (startEvent.value) {
                startEvent.value = undefined
                return
            }
            if (dragX.onPointerUp()) event.consume()
            if (dragY.onPointerUp()) event.consume()
        },
    })
}

/**
 * Attaches wheel listeners to the context component with the specified orientation.
 * @param wheel - an object that supports wheel scrolling
 * @param orientation - orientation of a scrollable content
 * @param percents - ability to tune delta (100% by default)
*/
@memo
export function UseWheelSupport(wheel: WheelSupport, orientation: Orientation, percents?: float): void {
    UseStyle({
        onPointerScroll: (event: PointerEvent) => {
            const delta: float = (orientation == Orientation.Horizontal) && (event.deltaX != 0) ? event.deltaX.toFloat() : event.deltaY.toFloat()
            // @SuppressWarnings("redundant-non-null-assertion", "implicit-truthiness")
            if (wheel.onPointerScroll(percents ? percents! * delta / 100 : delta)) event.consume()
        },
    })
}

/**
 * Attaches wheel listeners to the context component.
 * @param wheelX - an object that supports horizontal scrolling
 * @param wheelY - an object that supports vertical scrolling
 * @param percents - ability to tune delta (100% by default)
*/
@memo
export function UseWheelSupport2D(wheelX: WheelSupport, wheelY: WheelSupport, percents?: float): void {
    UseStyle({
        onPointerScroll: (event: PointerEvent) => {
            // @SuppressWarnings("redundant-non-null-assertion", "implicit-truthiness")
            if (wheelX.onPointerScroll(percents ? percents! * event.deltaX.toFloat() / 100 : event.deltaX.toFloat())) event.consume()
            // @SuppressWarnings("redundant-non-null-assertion", "implicit-truthiness")
            if (wheelY.onPointerScroll(percents ? percents! * event.deltaY.toFloat() / 100 : event.deltaY.toFloat())) event.consume()
        },
    })
}
