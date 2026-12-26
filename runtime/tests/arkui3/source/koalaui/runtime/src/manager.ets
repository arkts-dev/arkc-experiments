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

import { CoroutineExtras } from "arkruntime/debug";

import { createStateManager } from './core/State'
import { MutableState, StateManager } from './state'

const managers = new containers.ConcurrentHashMap<int, StateManager>()

/**
 * Retrieves the state manager assigned to the current worker.
 * If a state manager is already assigned to the current worker, it is returned.
 * If no state manager exists and the `create` parameter is `false`, an error is thrown.
 * If no state manager exists and the `create` parameter is `true`,
 * a new state manager is created and assigned to the current worker.
 * @param create - whether to create a new state manager if one is not assigned
 * @returns the state manager assigned to the current worker
 * @throws Error if no state manager exists and the `create` parameter is `false`
 */
export function getCurrentStateManager(create: boolean = false): StateManager {
    let manager = findCurrentStateManager()
    // @SuppressWarnings("implicit-truthiness")
    if (!manager) {
        if (!create) {
            throw new Error('StateManager is not set for the worker id=' + CoroutineExtras.getWorkerId())
        }
        manager = createStateManager()
        setCurrentStateManager(manager)
    }
    return manager
}

/**
 * Retrieves the state manager assigned to the current worker if it is set.
 * @returns the state manager assigned to the current worker, or `undefined`
 */
export function findCurrentStateManager(): StateManager | undefined {
    return managers.get(CoroutineExtras.getWorkerId())
}

/**
 * Assigns the state manager to the current worker.
 * @param manager - the state manager to assign, or `undefined` to remove the current assignment
 */
export function setCurrentStateManager(manager: StateManager | undefined): void {
    const worker = CoroutineExtras.getWorkerId()
    if (manager === undefined) {
        managers.delete(worker)
    } else {
        managers.set(worker, manager)
    }
}

/**
 * Initializes the state manager to the current worker.
 * @param reset - whether to reset the state manager assigned to the current worker
 * @throws Error if the state manager exists and the `reset` parameter is `false`
 */
export function initCurrentStateManager(reset: boolean = false): void {
    const manager = findCurrentStateManager()
    // @SuppressWarnings("implicit-truthiness")
    if (!manager) {
        setCurrentStateManager(createStateManager())
    } else if (reset) {
        manager.reset()
    } else {
        throw new Error('StateManager is already set for the worker id=' + CoroutineExtras.getWorkerId())
    }
}

/**
 * Finds a named state.
 * @param name - the unique name identifying the named state
 * @returns the mutable named state, or `undefined` if it is not found
 */
export function findNamedState<Value>(name: string, global?: boolean): MutableState<Value> | undefined {
    return getCurrentStateManager().stateBy<Value>(name, global)
}

/**
 * Gets the current value of a named state.
 * @param name - the unique name identifying the named state
 * @returns the current value stored in the found named state
 * @throws Error if a state with the given name is not found
 */
export function getNamedValue<Value>(name: string, global?: boolean): Value {
    return getCurrentStateManager().valueBy<Value>(name, global)
}
