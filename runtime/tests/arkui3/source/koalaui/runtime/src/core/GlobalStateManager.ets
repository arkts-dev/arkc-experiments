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

import { findCurrentStateManager, getCurrentStateManager, setCurrentStateManager } from '../manager'
import { ArrayState, ControlledScope, Equivalent, MutableState, StateManager, ValueTracker } from '../state'

/**
 * This class provides an access to the global state manager of the application.
 * @internal
 */
export class GlobalStateManager {
    private static sharedManager: StateManager | undefined = undefined

    private static get current(): StateManager | undefined {
        return findCurrentStateManager() ?? GlobalStateManager.sharedManager
    }

    /**
     * Returns the state manager for the current worker.
     * If it is undefined, it is automatically created.
     */
    static get instance(): StateManager {
        let current = GlobalStateManager.current
        if (current === undefined) {
            current = getCurrentStateManager(true)
            GlobalStateManager.sharedManager = current
        }
        return current
    }

    /**
     * Resets the state manager for the current worker.
     * @internal
     */
    static reset(): void {
        GlobalStateManager.instance.reset()
    }

    /**
     * Get state manager by coroutine id.
     * @internal
     */
    static GetLocalManager(): StateManager | undefined {
        return findCurrentStateManager()
    }

    /**
     * Store state manager by coroutine id.
     * @internal
     */
    static SetLocalManager(manager: StateManager | undefined): void {
        setCurrentStateManager(manager)
    }
}

/**
 * Updates all states in the specified state manager.
 * If the manager is not specified, the current state manager will be updated.
 */
export function updateStateManager(): void {
    const manager = getCurrentStateManager()
    manager.syncChanges()
    manager.updateSnapshot()
}

/**
 * Calls all scheduled callbacks in the specified state manager.
 * If the manager is not specified, the current state manager will be used.
 */
export function callScheduledCallbacks(): void {
    const manager = getCurrentStateManager()
    manager.callCallbacks()
    manager.syncChanges()
}

/**
 * Performs the specified callback function later
 * (before the next recomposition and after the current one).
 * @param callback - a function to perform between recompositions
 */
export function scheduleCallback(callback?: () => void): void {
    if (callback) { getCurrentStateManager().scheduleCallback(callback) }
}

/**
 * Creates new mutable state in the current state manager.
 * This state is valid until it is manually detached from the manager.
 * It will be detached automatically if it is in the {@link remember}.
 * Note that thoughtless state disposing can lead to memory leaks.
 * @param value - initial value to initialize the created state
 * @param equivalent - optional value comparator for a state
 * @param tracker - optional tracker of values assigned to a state
 * @returns new mutable state trackable by memo-functions
 */
export function mutableState<T>(value: T, equivalent?: Equivalent<T>, tracker?: ValueTracker<T>): MutableState<T> {
    return getCurrentStateManager().mutableState<T>(value, undefined, equivalent, tracker)
}

/**
 * Creates new mutable array state in the current state manager.
 * This state is valid until it is manually detached from the manager.
 * It will be detached automatically if it is in the {@link remember}.
 * Note that thoughtless state disposing can lead to memory leaks.
 * @param array - initial array to initialize the created state
 * @param equivalent - optional value comparator for a state
 * @returns new mutable array state trackable by memo-functions
 */
export function arrayState<T>(array?: ReadonlyArray<T>, equivalent?: Equivalent<T>): ArrayState<T> {
    return getCurrentStateManager().arrayState<T>(array, undefined, equivalent)
}

/**
 * Creates new mutable state in the current state manager.
 * This state is valid until it is manually detached from the manager.
 * Note that this state will not be automatically disconnected,
 * even if this function is called in memo-context.
 * Always call {@link Disposable.dispose} when the state is not needed to prevent memory leaks.
 * @see #mutableState
 */
export function globalMutableState<T>(value: T): MutableState<T> {
    return getCurrentStateManager().mutableState<T>(value, true)
}

/**
 * Creates new controlled scope in the current state manager.
 * This scope is valid until it is manually detached from the manager.
 * It will be detached automatically if it is in the {@link remember}.
 * Note that thoughtless scope disposing can lead to memory leaks.
 * @param invalidate - initial value to initialize the created state
 * @returns new mutable state trackable by memo-functions
 */
export function controlledScope(invalidate: () => void): ControlledScope {
    return getCurrentStateManager().controlledScope(0, invalidate)
}
