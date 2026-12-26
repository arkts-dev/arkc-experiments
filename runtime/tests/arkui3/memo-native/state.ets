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
export class Input<T> {
    private current: T;
    constructor(value: T) { this.current = value; }
    get value(): T { return this.current; }
}

export class Frame<T> {
    private result: T | undefined = undefined;
    private ready: boolean = false;
    private inputs: Map<int, Any> = new Map<int, Any>();
    private slots: FixedArray<Object | undefined> = new FixedArray<Object | undefined>(8);
    get lambdas(): FixedArray<Object | undefined> { return this.slots; }
    get unchanged(): boolean { return this.ready; }
    get cached(): T { return this.result as T; }
    recache(next?: T): T {
        this.ready = true;
        this.result = next;
        return next as T;
    }
    param<V>(index: int, value: V): Input<V> {
        if (this.inputs.get(index) !== value) { this.ready = false; }
        this.inputs.set(index, value);
        return new Input<V>(value);
    }
}

export class StateContext {
    private frames: Map<int, Object> = new Map<int, Object>();
    scope<T>(id: int, params: int, closures: int): Frame<T> {
        const previous = this.frames.get(id);
        if (previous !== undefined) { return previous as Frame<T>; }
        const frame = new Frame<T>();
        this.frames.set(id, frame);
        return frame;
    }
    compute<T>(id: int, factory: () => T): T { return factory(); }
}
