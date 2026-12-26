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

export interface Changes {
    /**
     * Finds the latest value change for the given state.
     * @param state - the state to search
     * @returns a reference to the latest value change for the given state,
     *          or `undefined` if there is no any registered changes
     */
    getChange<Value>(state: Object): AtomicReference<Value> | undefined

    /**
     * Removes all changes.
     */
    clear(): void
}

export class Journal implements Changes {
    private readonly current = new AtomicReference<Chunk>(new Chunk())

    /**
     * Sets the journal marker to separate changes.
     */
    setMarker(): void {
        if (this.current.load().map.size > 0) {
            const chunk = new Chunk()
            chunk.previous.store(this.current.exchange(chunk))
        }
    }

    /**
     * Registers the value change for the given state.
     * @param state - the state to update
     * @param value - the new value for the given state
     */
    addChange<Value>(state: Object, value: Value): void {
        this.current.load().map.set(state, new AtomicReference<Value>(value))
    }

    /**
     * @returns all marked changes to process,
     *          or `undefined` if there is no any registered changes
     */
    getChanges(): Changes | undefined {
        const reference = this.current.load().previous
        return reference.load() ? new ChunkChanges(reference) : undefined
    }

    /**
     * Finds the latest value change for the given state.
     * @param state - the state to search
     * @returns a reference to the latest value change for the given state,
     *          or `undefined` if there is no any registered changes
     */
    getChange<Value>(state: Object): AtomicReference<Value> | undefined {
        return find<Value>(state, this.current.load())
    }

    /**
     * Removes all changes.
     */
    clear(): void {
        clear(this.current.exchange(new Chunk()))
    }

    /**
     * Returns the cached array to store changes.
     * The copy of the given array is created on first change.
     * @param state - the corresponding array state
     * @param array - current snapshot of the array state
     * @returns the cached array registered for the given state
     * @experimental
     */
    getCachedArray<Item>(state: Object, array: Array<Item>): Array<Item> {
        const chunk = this.current.load()
        const change = chunk.get<Array<Item>>(state)
        if (change) { return change.load() }
        const copy = Array.from<Item>(find<Array<Item>>(state, chunk.previous.load())?.load() ?? array)
        chunk.map.set(state, new AtomicReference<Array<Item>>(copy))
        return copy
    }
}

class ChunkChanges implements Changes {
    private reference: AtomicReference<Chunk | undefined>

    constructor(reference: AtomicReference<Chunk | undefined>) {
        this.reference = reference
    }

    getChange<Value>(state: Object): AtomicReference<Value> | undefined {
        return find<Value>(state, this.reference.load())
    }

    clear(): void {
        clear(this.reference.exchange(undefined))
    }
}

class Chunk {
    readonly previous = new AtomicReference<Chunk | undefined>(undefined)
    readonly map = new containers.ConcurrentHashMap<Object, Object>()

    get<Value>(state: Object): AtomicReference<Value> | undefined {
        const change = this.map.get(state)
        // @SuppressWarnings("unchecked-cast", "implicit-truthiness")
        if (change) { return change as AtomicReference<Value> }
        return undefined
    }
}

/**
 * Finds the latest value change for the given state starting from the specified chunk.
 * @param state - the state to search
 * @param chunk - the chunk of changes to start search from
 * @returns a reference to the latest value change for the given state,
 *          or `undefined` if there is no any registered changes
 */
function find<Value>(state: Object, chunk?: Chunk): AtomicReference<Value> | undefined {
    while (chunk) {
        const change = chunk.get<Value>(state)
        if (change) { return change }
        chunk = chunk.previous.load()
    }
    return undefined
}

function clear(chunk?: Chunk) {
    while (chunk) {
        chunk = chunk.previous.exchange(undefined)
    }
}
