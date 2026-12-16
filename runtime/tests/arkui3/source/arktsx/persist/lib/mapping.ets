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
import { Disposable, globalMutableState, MutableState } from 'arkui.incremental.runtime'
import { JsonSerializer } from './json'
import { Serializer } from './serializer'
import { JsonStorage } from './storage'

/**
 * This is a base class for managing named reactive states.
 * It provides a generic container for {@link Disposable} states keyed by name,
 * with lifecycle management and reactive change tracking.
 *
 * Delegates raw storage operations (read, write, batch, close) to the
 * provided {@link JsonStorage} implementation, keeping state management
 * independent of the underlying storage backend.
 *
 * **Lifecycle management:**
 * - All stored states must implement {@link Disposable}
 * - When a disposed state is accessed, it is automatically replaced
 * - Disposing the map serializes pending changes via {@link JsonStorage.batch}
 *   and closes the storage via {@link JsonStorage.close}
 */
export class NamedStateMap implements Disposable {
    private readonly version = globalMutableState(Number.MIN_SAFE_INTEGER)
    private readonly map = new Map<string, Serializable>()
    private readonly storage?: JsonStorage
    private readonly storageSync?: () => void
    private serializationNeeded: boolean = false
    // Assigned in the constructor: field initializers may not reference `this`.
    private readonly markDirty: ModifyListener

    /**
     * Creates a new map for managing named reactive states.
     *
     * @param storage - optional storage backend for persisting state values
     */
    constructor(storage?: JsonStorage) {
        this.markDirty = (state) => {
            state.serializationNeeded = true
            this.serializationNeeded = true
        }
        this.storage = storage
        this.storageSync = storage
            ? storageSync(storage, this.map)
            : undefined
    }

    /**
     * Reads a single value from the underlying storage without creating a reactive state.
     *
     * Unlike {@link getState}, this method does not subscribe to changes — it returns
     * the deserialized value directly. If no stored content is found, the given
     * supplier is used as a fallback.
     *
     * @param name - unique identifier for the state
     * @param supplier - fallback value or factory if no stored content exists
     * @param serializer - serializer to deserialize the stored content
     * @returns the deserialized value from storage, or the supplier result
     */
    get<Value>(name: string, supplier: (() => Value) | Value, serializer?: Serializer<Value>): Value {
        const content = this.storage?.findContent(name)
        if (content === undefined) { return resolve(supplier) }
        // @SuppressWarnings("implicit-truthiness")
        if (!serializer) { serializer = JsonSerializer.resolve(resolve(supplier)) }
        return serializer.deserialize(content)
    }

    /**
     * Returns a named reactive state with serialization support.
     * If an existing non-disposed state is found, it is returned directly.
     * Otherwise, a new state is created from the stored content
     * (via {@link JsonStorage.findContent}) or from the given supplier.
     *
     * @param name - unique identifier for the state
     * @param supplier - initial value supplier for a new state
     * @param serializer - serializer for state persistence
     * @returns an existing or newly created state
     */
    getState<Value>(name: string, supplier: (() => Value) | Value, serializer?: Serializer<Value>): MutableState<Value> {
        const version = this.version.value // subscribe on access
        const old = this.map.get(name)
        // @SuppressWarnings("implicit-truthiness")
        if (old) {
            // @SuppressWarnings("unchecked-cast")
            if (!old.disposed) { return old as MutableState<Value> }
            this.version.value = version + 1 // mark as modified on replace
        }
        let value: Value
        const content = this.storage?.findContent(name)
        if (content === undefined) {
            value = resolve(supplier)
            // @SuppressWarnings("implicit-truthiness")
            if (!serializer) {
                serializer = JsonSerializer.resolve(value)
            }
        } else {
            // @SuppressWarnings("implicit-truthiness")
            if (!serializer) {
                serializer = JsonSerializer.resolve(resolve(supplier))
            }
            value = serializer.deserialize(content)
        }
        const state = new SerializableState<Value>(value, serializer, this.markDirty)
        if (content === undefined) { this.markDirty(state) }
        if (!this.disposed) this.map.set(name, state)
        return state
    }

    /**
     * Marks a named reactive state as disposed
     * so that its associated record will be removed from persistent storage
     * during the next serialization.
     *
     * @param name - unique identifier of the state to delete
     */
    disposeState(name: string): void {
        this.map.get(name)?.dispose()
    }

    /**
     * Check if the map has been disposed.
     *
     * @returns `true` if the map is disposed, `false` otherwise
     */
    get disposed(): boolean {
        return this.version.disposed
    }

    /**
     * Dispose the map and all contained states.
     *
     * If any states have been modified, they are serialized first
     * via {@link serialize} before the underlying storage is closed
     * via {@link JsonStorage.close}.
     * After disposal, the map cannot be reused.
     */
    dispose(): void {
        if (!this.version.disposed) {
            try {
                this.serialize()
                this.storage?.close()
            } finally {
                this.map.forEach((state: Serializable) => { state.dispose() })
                this.map.clear()
                this.version.dispose()
            }
        }
    }

    /**
     * Serializes all modified states to persistent storage.
     *
     * Uses the pre-built {@link storageSync} closure to iterate
     * dirty states and write each one via {@link JsonStorage.setContent},
     * all within a {@link JsonStorage.batch} call so that the
     * storage backend can wrap the operation in a transaction
     * (e.g., SQLite) or flush to disk afterward.
     * Returns early if no state has been modified
     * since the last serialization pass,
     * avoiding unnecessary IO operations.
     */
    serialize(): void {
        const storageSync = this.storageSync
        if (storageSync !== undefined && this.serializationNeeded && !this.disposed && this.map.size > 0) {
            this.storage?.batch(storageSync)
            this.serializationNeeded = false
        }
    }
}

function resolve<Value>(supplier: (() => Value) | Value): Value {
    return supplier instanceof Function
        // @SuppressWarnings("unchecked-cast")
        ? (supplier as (() => Value))()
        : supplier
}

/**
 * Creates a pre-built closure that iterates all states
 * and writes each dirty entry to the given {@link JsonStorage}.
 *
 * The closure is intended to be passed to {@link JsonStorage.batch}
 * so that the storage backend can wrap the iteration in a transaction
 * or flush to disk afterward.
 *
 * @param storage - the storage backend to write to
 * @param map - the map of named states to iterate
 * @returns a closure that performs the full sync pass
 */
function storageSync(storage: JsonStorage, map: Map<string, Serializable>): () => void {
    const serializeIfNeeded = (state: Serializable, name: string) => {
        if (state.serializationNeeded) {
            storage.setContent(name, state.disposed ? undefined : state.serialize())
            state.serializationNeeded = false
        }
    }
    return () => { map.forEach(serializeIfNeeded) }
}

/**
 * Interface for states that can serialize their own value to a string representation.
 */
interface Serializable extends Disposable {
    /**
     * Flag indicating whether the current value should be serialized or not.
     */
    serializationNeeded: boolean

    /**
     * Converts the current value to a string representation
     * that can later be used to reconstruct an equivalent object.
     *
     * Implementations should:
     * - Include all essential state information
     * - Handle circular references appropriately
     * - Produce deterministic output for same state
     * - Handle edge cases (`null` values, empty collections, etc.)
     *
     * @returns a string representation of the current value
     * @throws an error if serialization fails
     */
    serialize(): string
}

type ModifyListener = (state: Serializable) => void

/**
 * A mutable state wrapper that combines
 * reactive state management with bidirectional serialization.
 */
class SerializableState<Value> implements Serializable, MutableState<Value> {
    private readonly state: MutableState<Value>
    private readonly serializer: Serializer<Value>
    private readonly markDirty: ModifyListener
    serializationNeeded = false

    /**
     * Create a new serializable reactive state.
     *
     * @param value - initial state value
     * @param serializer - serializer for state persistence
     * @param markDirty - callback to notify that this state requires serialization
     */
    constructor(value: Value, serializer: Serializer<Value>, markDirty: ModifyListener) {
        this.state = globalMutableState(value)
        this.serializer = serializer
        this.markDirty = markDirty
    }

    /**
     * Sets a new state value and updates serialization tracking.
     *
     * @param value - new state value to set
     */
    set value(value: Value) {
        const equal = this.state.value === value
        this.state.value = value
        if (!equal && !this.serializationNeeded && !this.state.disposed) { this.markDirty(this) }
    }

    /**
     * @returns the current value
     */
    get value(): Value {
        return this.state.value
    }

    /**
     * @returns `true` if the value changed since last access
     */
    get modified(): boolean {
        return this.state.modified
    }

    /**
     * @returns `true` if the state is already disposed
     */
    get disposed(): boolean {
        return this.state.disposed
    }

    /**
     * Disposes the state and releases resources.
     */
    dispose(): void {
        if (!this.serializationNeeded && !this.state.disposed) { this.markDirty(this) }
        this.state.dispose()
    }

    /**
     * Converts the current value to a string representation
     * that can later be used to reconstruct an equivalent object.
     *
     * @returns a string representation of the current value
     */
    serialize(): string {
        return this.serializer.serialize(this.state.value)
    }
}
