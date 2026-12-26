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

import { memo, memo_intrinsic, memo_skip } from '../annotations'
import { __context, __id } from '../internals'
import { scheduleCallback } from '../core/GlobalStateManager'
import { __memo_context_type, __memo_id_type, ArrayState, ControlledScope, MutableState, ReadableState } from '../state'

/**
 * It calculates the value of the given lambda and caches its result.
 * In contrast to the `remember` function, the given lambda can be recalculated
 * if it uses values of states (including parameters of memo-functions).
 * If the given lambda does not use any state, it will be calculated only once.
 *
 * @param compute - a function to compute cacheable result
 * @returns the last calculated value
 * @see remember
 * @experimental
 */
@memo_intrinsic()
export function memoize<Value>(compute: () => Value): Value {
    const scope = __context().scope<Value>(__id(), 0, 0)
    return scope.unchanged ? scope.cached : scope.recache(compute())
}

/**
 * It computes the value of the given lambda, caches its result,
 * and notifies that this method is removed from the composition.
 * In contrast to the `rememberDisposable` function,
 * the given lambda can be recomputed if the used states are modified.
 *
 * @param compute - a function to compute cacheable result
 * @param cleanup - a function to clean up computed result on dispose
 * @returns the last calculated value
 * @see rememberDisposable
 */
@memo_intrinsic()
export function memoizeDisposable<Value>(compute: () => Value, cleanup: (value: Value | undefined) => void): Value {
    const scope = __context().scopeEx<Value>(__id(), 0, 0, undefined, undefined, cleanup)
    return scope.unchanged ? scope.cached : scope.recache(compute())
}

/**
 * This side effect invokes `onAttach` once when attaching to the composition.
 * Also, it invokes `onDetach` once when detaching from the composition.
 * Note that both callbacks are invoked during recomposition.
 * Therefore, it is recommended to use {@link scheduleCallback}.
 *
 * @param onAttach - a function to run on attach
 * @param onDetach - a function to run on detach
 * @see once
 * @see remember
 */
@memo_intrinsic()
export function memoLifecycle(onAttach: () => void, onDetach: () => void): void {
    const scope = __context().scopeOnce<undefined>(__id(), (_: undefined) => onDetach())
    if (scope.unchanged) {
        scope.cached
    } else {
        onAttach()
        scope.recache()
    }
}

/**
 * This side effect invokes `callback` once when attaching to the composition.
 * Note that the given callback is invoked during recomposition.
 * Therefore, it is recommended to use {@link scheduleCallback}.
 * @param callback - a function to run on attach
 * @see remember
 */
@memo_intrinsic()
export function once(callback: () => void): void {
    const scope = __context().scopeOnce<undefined>(__id())
    if (scope.unchanged) {
        scope.cached
    } else {
        callback()
        scope.recache()
    }
}

/**
 * It calculates the value of the given lambda and caches its result.
 * In contrast to the `memo` function, the given lambda is calculated only once
 * even if it uses values of states (including parameters of memo-functions).
 *
 * @param compute - a function to compute cacheable result
 * @returns the last calculated value
 * @see memoize
 */
@memo_intrinsic()
export function remember<Value>(compute: () => Value): Value {
    const scope = __context().scopeOnce<Value>(__id())
    return scope.unchanged ? scope.cached : scope.recache(compute())
}

/**
 * It calculates the value of the given lambda, caches its result,
 * and notifies, that this method is removed from the composition.
 *
 * @param compute - a function to compute cacheable result
 * @param cleanup - a function to clean up computed result on dispose
 * @returns the last calculated value
 * @see remember
 */
@memo_intrinsic()
export function rememberDisposable<Value>(compute: () => Value, cleanup: (value: Value | undefined) => void): Value {
    const scope = __context().scopeOnce<Value>(__id(), cleanup)
    return scope.unchanged ? scope.cached : scope.recache(compute())
}

/**
 * Creates remembered state which can be updated from anywhere,
 * and if changed - all dependent memo functions recache automatically.
 * Note that you can specify the value directly for primitive values,
 * which do not require computations or memory allocation.
 * It is highly recommended to provide a lambda for all others values.
 *
 * @param initial - initial value supplier used on the state creation
 * @returns a state remembered for the current code position
 */
@memo_intrinsic()
export function rememberMutableState<Value>(initial: (() => Value) | Value): MutableState<Value> {
    const scope = __context().scopeOnce<MutableState<Value>>(__id())
    return scope.unchanged ? scope.cached : scope.recache(__context()
        .mutableState<Value>(
            initial instanceof Function
                // @SuppressWarnings("unchecked-cast")
                ? (initial as (() => Value))()
                : initial)
    )
}

/**
 * Creates remembered array state which can be updated from anywhere,
 * and if changed - all dependent memo functions recache automatically.
 * @param initial - initial array supplier used on the state creation
 * @returns an array state remembered for the current code position
 */
@memo_intrinsic()
export function rememberArrayState<Value>(initial?: () => ReadonlyArray<Value>): ArrayState<Value> {
    const scope = __context().scopeOnce<ArrayState<Value>>(__id())
    return scope.unchanged ? scope.cached : scope.recache(__context().arrayState<Value>(initial?.()))
}

/**
 * @param promise - result of asynchronous function
 * @param state - state to receive computed value on success or `undefined` value on error
 * @param onError - custom callback to handle error cause
 */
function applyPromiseToState<Value>(promise: Promise<Value>, state: MutableState<Value | undefined>, onError?: (error: Throwable) => void): void {
    promise
        .then<Value>((value: Value): Value => {
            state.value = value
            return value
        })
        .catch<void>((error): void => {
            state.value = undefined
            onError?.(error)
        })
}

/**
 * Creates remembered state which will be computed asynchronously
 * when added to the current scope or when the key parameter changes.
 * Note that the value will be undefined until the promise is fulfilled.
 * The function that promises to compute the state value will be called later.
 *
 * @param compute - function that starts asynchronous computations
 * @param initial - optional value for initializing the state
 * @param onError - optional callback to notify when the promise is rejected
 */
@memo()
export function rememberAsyncState<Value>(
    @memo_skip() compute: () => Promise<Value | undefined>,
    @memo_skip() initial?: Value,
    @memo_skip() onError?: (error: Throwable) => void
): ReadableState<Value | undefined> {
    const result = rememberMutableState<Value | undefined>(initial)
    scheduleCallback(() => { applyPromiseToState<Value | undefined>(compute(), result, onError) })
    return result
}

/**
 * Creates remembered state which will be computed asynchronously
 * when added to the current scope or when the key parameter changes.
 * Note that the value will be undefined until the promise is fulfilled.
 *
 * @param key - parameter to trigger recomputation
 * @param compute - function that starts asynchronous computations
 * @param initial - optional value for initializing the state
 * @param onError - optional callback to notify when the promise is rejected
 */
@memo()
export function rememberAsyncStateWithKey<Key, Value>(
    key: Key,
    @memo_skip() compute: (key: Key) => Promise<Value | undefined>,
    @memo_skip() initial?: Value,
    @memo_skip() onError?: (error: Throwable) => void
): ReadableState<Value | undefined> {
    const result = rememberMutableState<Value | undefined>(initial)
    const keyLocal: Key = key // subscribe to a key changes
    scheduleCallback(() => { applyPromiseToState<Value | undefined>(compute(keyLocal), result, onError) })
    return result
}

/**
 * @param invalidate - callback that will be notified when any state is modified within the scope
 * @return a user-controlled scope which can be used outside of the incremental update
 */
@memo_intrinsic()
export function rememberControlledScope(invalidate: () => void): ControlledScope {
    const scope = __context().scopeOnce<ControlledScope>(__id())
    return scope.unchanged ? scope.cached : scope.recache(__context().controlledScope(__id(), invalidate))
}
