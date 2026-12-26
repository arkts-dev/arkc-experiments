/**
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

module arkui.incremental.runtime.state

export type __memo_context_type = StateContext;
export type __memo_id_type = int;

// Small, observable implementation of the protocol for SDK-independent compiler tests.
export class Observer {
    dirty: boolean = true;
    parent: Observer | undefined = undefined;
}

let active: Observer | undefined = undefined;

export class Input<T> {
    private readers = new Set<Observer>();
    private current: T;
    constructor(value: T) { this.current = value; }
    get value(): T {
        const observer = active;
        if (observer !== undefined) { this.readers.add(observer); }
        return this.current;
    }

    set value(next: T) {
        if (this.current === next) { return; }
        this.current = next;
        for (const reader of this.readers) {
            let frame: Observer | undefined = reader;
            while (frame !== undefined && !frame.dirty) {
                frame.dirty = true;
                frame = frame.parent;
            }
        }
    }
}

export class Frame<T> extends Observer {
    private result: T | undefined = undefined;
    private inputs: FixedArray<Object | undefined>;
    private slots: FixedArray<Object | undefined>;
    constructor(params: int, closures: int) {
        super();
        this.inputs = new FixedArray<Object | undefined>(params);
        this.slots = new FixedArray<Object | undefined>(closures);
    }
    get lambdas(): FixedArray<Object | undefined> { return this.slots; }
    get unchanged(): boolean {
        if (!this.dirty) { return true; }
        this.parent = active;
        active = this;
        return false;
    }
    get cached(): T {
        // Only a completed frame can return a cached result, including void.
        // @SuppressWarnings("unchecked-cast")
        return this.result as T;
    }
    recache(next?: T): T {
        active = this.parent;
        this.dirty = false;
        this.result = next;
        return this.cached;
    }
    param<V>(index: int, value: V): Input<V> {
        const previous = this.inputs[index];
        if (previous !== undefined) {
            // A parameter slot keeps its declared type across renders.
            // @SuppressWarnings("unchecked-cast")
            const input = previous as Input<V>;
            input.value = value;
            return input;
        }
        const input = new Input<V>(value);
        this.inputs[index] = input;
        return input;
    }
}

export class StateContext {
    node: Object | undefined = undefined;
    private frames: Map<int, Object> = new Map<int, Object>();
    scope<T>(id: int, params: int, closures: int): Frame<T> {
        const previous = this.frames.get(id);
        if (previous !== undefined) {
            // The call site fixes the result type for this ID.
            // @SuppressWarnings("unchecked-cast")
            return previous as Frame<T>;
        }
        const frame = new Frame<T>(params, closures);
        this.frames.set(id, frame);
        return frame;
    }
    compute<T>(id: int, factory: () => T): T {
        const frame = this.scope<T>(id, 0, 0);
        return frame.unchanged ? frame.cached : frame.recache(factory());
    }
}
