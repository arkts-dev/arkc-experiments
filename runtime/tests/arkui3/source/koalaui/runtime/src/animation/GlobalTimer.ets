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

import { Logger } from '../common/Logger'
import { getCurrentStateManager } from '../manager'
import { MutableState, StateContext } from '../state'

const GLOBAL_ANIMATION_TIMER = 'ohos.koala.runtime.global.animation.timer'

/**
 * @returns the state for the global animation timer, or `undefined`
 */
export function getAnimationTimer(context: StateContext = getCurrentStateManager()): MutableState<long> | undefined {
    return context.stateBy<long>(GLOBAL_ANIMATION_TIMER, true)
}

/**
 * Creates and initializes the global animation timer state.
 * @param initial - initial timestamp for a timer
 * @param context - state context to use for creating the timer state
 * @returns new state for the global animation timer
 * @throws an error if it is already initialized
 */
export function createAnimationTimer(initial: long, context: StateContext = getCurrentStateManager()): MutableState<long> {
    // @SuppressWarnings("implicit-truthiness")
    if (getAnimationTimer(context)) {
        throw new Error('the global animation timer is already initialized')
    }
    return context.namedState(GLOBAL_ANIMATION_TIMER, () => initial, true)
}

/**
 * Returns the current animation timer value.
 * @param context - state context to use for accessing the timer state
 * @returns current animation timer value, or 0 if timer is not initialized
 */
export function getAnimationTime(context: StateContext = getCurrentStateManager()): long {
    const timer = getAnimationTimer(context)
    // @SuppressWarnings("implicit-truthiness")
    if (timer) { return timer.value }
    Logger.shared.warning('animation timer is not specified', true)
    return 0
}
