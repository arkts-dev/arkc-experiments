/*
 * Copyright (c) 2022-2024 Huawei Device Co., Ltd.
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

import { KSerializerBuffer } from './InteropTypes';

export type CallbackType = (args: KSerializerBuffer, length: int) => int;
export type VoidCallbackType = (args: KSerializerBuffer, length: int) => void;

class CallbackRecord {
    public readonly callback: CallbackType;
    public readonly autoDisposable: boolean;

    constructor(callback: CallbackType, autoDisposable: boolean) {
        this.callback = callback;
        this.autoDisposable = autoDisposable;
    }
}

class CallbackRegistry {
    static INSTANCE = new CallbackRegistry();

    private readonly callbacks = new containers.ConcurrentHashMap<int, CallbackRecord>();
    private readonly id = new AtomicInt(1024);

    constructor() {
        this.callbacks.set(
            0,
            new CallbackRecord((args: KSerializerBuffer, length: int): never => {
                console.log(`Callback 0 called with args = ${args} and length = ${length}`);
                throw new Error(`Null callback called`);
            }, false)
        );
    }

    wrap(callback: CallbackType, autoDisposable: boolean): int {
        const id = this.id.fetchAdd(1);
        this.callbacks.set(id, new CallbackRecord(callback, autoDisposable));
        return id;
    }

    wrapSystem(id: int, callback: CallbackType, autoDisposable: boolean): int {
        this.callbacks.set(id, new CallbackRecord(callback, autoDisposable));
        return id;
    }

    call(id: int, args: KSerializerBuffer, length: int): int {
        const record = this.callbacks.get(id);
        // A one-shot callback must be claimed before running user code.
        if (record === undefined || (record.autoDisposable && !this.callbacks.delete(id))) {
            throw new Error(`Disposed or unwrapped callback called (id = ${id})`);
        }
        return record.callback(args, length);
    }

    dispose(id: int): void {
        this.callbacks.delete(id);
    }
}

export function wrapCallback(callback: CallbackType, autoDisposable: boolean = true): int {
    return CallbackRegistry.INSTANCE.wrap(callback, autoDisposable);
}

export function wrapVoidCallback(callback: VoidCallbackType, autoDisposable: boolean = true): int {
    return wrapCallback((args: KSerializerBuffer, length: int): int => {
        callback(args, length);
        return 0;
    }, autoDisposable);
}

export function wrapSystemCallback(id: int, callback: CallbackType): int {
    return CallbackRegistry.INSTANCE.wrapSystem(id, callback, false);
}

export function disposeCallback(id: int): void {
    CallbackRegistry.INSTANCE.dispose(id);
}

export function callCallback(id: int, args: KSerializerBuffer, length: int): int {
    return CallbackRegistry.INSTANCE.call(id, args, length);
}
