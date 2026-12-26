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

import { getAnimationTime } from './GlobalTimer'
import { TimeAnimation, constAnimation } from './TimeAnimation'
import { getCurrentStateManager } from '../manager'
import { ComputableState, MutableState, ReadableState, StateContext } from '../state'


/**
 * This interface represents a pauseable animated state,
 * which value is changed according to the given animation.
 * @see animatedState
 * @see mutableAnimatedState
 * @see stateAnimator
 */
export interface AnimatedState<Value> extends ReadableState<Value> {
    /**
     * The current animation definition.
     * Setting it replaces the animation: if the state is not paused,
     * the new animation starts immediately,
     * otherwise it waits until the state is resumed.
     */
    animation: TimeAnimation<Value>
    /**
     * Returns `true` while the underlying animation is running,
     * i.e. it has been started and has not reached its end.
     */
    readonly running: boolean
    /**
     * Returns `true` while the animation is paused.
     * Setting it to `false` resumes the animation, `true` pauses it.
     */
    paused: boolean
}

/**
 * Creates an animated state that could later be used as a data source for animations.
 * @param animation - the animation definition used to compute the state value
 * @param startNow - `true` to start the animation immediately after creation;
 *                   `false` (default) to create it in the paused state
 * @returns an animated state driven by the specified animation
 * @see mutableAnimatedState
 * @see stateAnimator
 */
export function animatedState<V>(animation: TimeAnimation<V>, startNow: boolean = false): AnimatedState<V> {
    return new AnimatedStateImpl<V>(animation, startNow, getCurrentStateManager())
}


/**
 * This interface represents a mutable animated state,
 * which value is changed according to the given animation.
 * If its value is changed by a user, a new animation is created
 * to change the current value to the target one.
 * @see mutableAnimatedState
 */
export interface MutableAnimatedState<Value> extends MutableState<Value> {
    /**
     * The current animation definition.
     * Setting it replaces the animation used to animate the value.
     */
    animation: TimeAnimation<Value>
    /**
     * Returns `true` while the underlying animation is running,
     * i.e. it has been started and has not reached its end.
     */
    readonly running: boolean
}

/**
 * Creates and remembers a mutable state
 * that automatically animates the value as it changes.
 * Assigning a new value creates a new animation
 * that smoothly changes the value
 * from the current one to the assigned target.
 * @param initial - initial value of the state
 * @param animationProvider - factory producing a new animation from the current value and the target one
 * @returns a mutable state that automatically animates the value as it changes
 * @see animatedState
 */
export function mutableAnimatedState<Value>(initial: Value, animationProvider: ImplicitAnimationProvider<Value>): MutableAnimatedState<Value> {
    return new MutableAnimatedStateImpl<Value>(initial, animationProvider, getCurrentStateManager())
}

/**
 * A factory producing a new animation
 * that changes the value from the start to the target one.
 * @param from - the start value of the animation (the current state value)
 * @param to - the target value of the animation (the newly assigned value)
 * @returns a new animation that changes the value from `from` to `to`
 */
export type ImplicitAnimationProvider<Value> = (from: Value, to: Value) => TimeAnimation<Value>


/**
 * This interface represents a value provider with an ability
 * to choose the value animation by a controllable parameter.
 * Changing the parameter recreates the underlying animation.
 * @see stateAnimator
 */
export interface StateAnimator<Parameter, Value> extends ReadableState<Value> {
    /**
     * The controlling parameter.
     * Setting it recreates the animation via the animation provider.
     */
    parameter: Parameter
}

/**
 * Creates a state animator with a controllable parameter.
 * When the parameter is changed, the animation is recreated.
 * @param parameter - initial value of the controlling parameter
 * @param animationProvider - factory producing a new animation when the parameter changes;
 *                            it receives the new parameter and the current value (or `undefined` on creation)
 * @returns a state animator with the animation created for the given parameter
 * @see animatedState
 */
export function stateAnimator<P, V>(parameter: P, animationProvider: ParametrizedAnimationProvider<P, V>): StateAnimator<P, V> {
    return new StateAnimatorImpl<P, V>(parameter, animationProvider, getCurrentStateManager())
}

/**
 * A factory producing a new animation when the parameter changes.
 * @param parameter - the new value of the controlling parameter
 * @param value - the current animated value at the moment the animation is recreated,
 *                or `undefined` when the animator is being created
 * @returns a new animation corresponding to the given parameter
 */
export type ParametrizedAnimationProvider<P, V> = (parameter: P, value: V | undefined) => TimeAnimation<V>


// IMPLEMENTATION DETAILS: DO NOT USE IT DIRECTLY


/**
 * The base implementation shared by {@link animatedState},
 * {@link mutableAnimatedState}, and {@link stateAnimator}.
 *
 * The animated value is exposed as a {@link ComputableState}
 * that is recomputed every time one of its dependencies changes:
 * the global animation timer (via `getAnimationTime`),
 * the current animation (`animationState`),
 * or the paused flag (`pausedState`).
 * On each recomputation the running flag (`runningState`)
 * is refreshed from the animation's own `running` property.
 *
 * ```mermaid
 * flowchart LR
 *     timer(["getAnimationTime(context)<br/>(global animation timer)"]) --> valueState
 *     animationState["animationState<br/>MutableState of TimeAnimation"] --> valueState
 *     pausedState["pausedState<br/>MutableState of boolean"] --> valueState
 *     valueState["valueState<br/>ComputableState of Value"] -- "finally" --> runningState["runningState<br/>MutableState of boolean"]
 * ```
 */
class AnimatedStateImpl<Value> implements AnimatedState<Value> {
    private readonly timeProvider: () => long
    private readonly animationState: MutableState<TimeAnimation<Value>>
    private readonly runningState: MutableState<boolean>
    private readonly pausedState: MutableState<boolean>
    private readonly valueState: ComputableState<Value>

    constructor(animation: TimeAnimation<Value>, startNow: boolean, context: StateContext) {
        this.timeProvider = () => getAnimationTime(context)
        this.animationState = context.mutableState(animation)
        this.runningState = context.mutableState<boolean>(startNow)
        this.pausedState = context.mutableState<boolean>(!startNow)
        this.valueState = context.computableState<Value>((_context: StateContext): Value => {
            try {
                const time = this.timeProvider()
                if (this.pausedState.modified) {
                    if (this.paused) {
                        this.animation.onPause(time)
                    } else {
                        this.animation.onStart(time)
                    }
                }
                // compute value from the time provided
                return this.animation.getValue(time)
            } finally {
                // update running state if needed
                this.runningState.value = this.animation.running
            }
        })
        if (startNow) {
            this.animation.onStart(this.timeProvider())
        }
    }

    dispose(): void {
        this.animationState.dispose()
        this.runningState.dispose()
        this.pausedState.dispose()
        this.valueState.dispose()
    }

    get disposed(): boolean {
        return this.valueState.disposed
    }

    get modified(): boolean {
        return this.valueState.modified
    }

    get value(): Value {
        return this.valueState.value
    }

    get animation(): TimeAnimation<Value> {
        return this.animationState.value
    }

    set animation(animation: TimeAnimation<Value>) {
        if (this.animation === animation) { return } // nothing to change
        this.animationState.value = animation
        if (!this.paused) { animation.onStart(this.timeProvider()) }
    }

    get running(): boolean {
        return this.runningState.value
    }

    get paused(): boolean {
        return this.pausedState.value
    }

    set paused(paused: boolean) {
        this.pausedState.value = paused
    }
}


/**
 * Implementation of {@link MutableAnimatedState}
 * that wraps an {@link AnimatedStateImpl}
 * and recreates the underlying animation on every value assignment.
 */
class MutableAnimatedStateImpl<Value> implements MutableAnimatedState<Value> {
    private readonly animatedState: AnimatedStateImpl<Value>
    private readonly animationProvider: ImplicitAnimationProvider<Value>

    constructor(initial: Value, animationProvider: ImplicitAnimationProvider<Value>, context: StateContext) {
        this.animatedState = new AnimatedStateImpl<Value>(constAnimation(initial), true, context)
        this.animationProvider = animationProvider
    }

    dispose(): void {
        this.animatedState.dispose()
    }

    get disposed(): boolean {
        return this.animatedState.disposed
    }

    get modified(): boolean {
        return this.animatedState.modified
    }

    get value(): Value {
        return this.animatedState.value
    }

    set value(value: Value) {
        this.animatedState.animation = this.animationProvider(this.value, value)
    }

    get animation(): TimeAnimation<Value> {
        return this.animatedState.animation
    }

    set animation(animation: TimeAnimation<Value>) {
        this.animatedState.animation = animation
    }

    get running(): boolean {
        return this.animatedState.running
    }
}


/**
 * Implementation of {@link StateAnimator}
 * that keeps the controlling parameter in a {@link MutableState}
 * and recreates the underlying animation whenever the parameter changes.
 */
class StateAnimatorImpl<P, V> implements StateAnimator<P, V> {
    private readonly parameterState: MutableState<P>
    private readonly animatedState: AnimatedStateImpl<V>
    private readonly animationProvider: ParametrizedAnimationProvider<P, V>

    constructor(parameter: P, animationProvider: ParametrizedAnimationProvider<P, V>, context: StateContext) {
        this.parameterState = context.mutableState<P>(parameter)
        this.animatedState = new AnimatedStateImpl<V>(animationProvider(parameter, undefined), true, context)
        this.animationProvider = animationProvider
    }

    dispose(): void {
        this.parameterState.dispose()
        this.animatedState.dispose()
    }

    get disposed(): boolean {
        return this.animatedState.disposed
    }

    get modified(): boolean {
        return this.animatedState.modified
    }

    get value(): V {
        return this.animatedState.value
    }

    get parameter(): P {
        return this.parameterState.value
    }

    set parameter(parameter: P) {
        if (this.parameter === parameter) { return } // nothing to change
        this.parameterState.value = parameter
        this.animatedState.animation = this.animationProvider(parameter, this.value)
    }
}
