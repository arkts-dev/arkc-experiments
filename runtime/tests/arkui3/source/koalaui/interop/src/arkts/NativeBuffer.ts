/*
 * Copyright (c) 2024 Huawei Device Co., Ltd.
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

import { memory } from "arkruntime/unsafe";

import { pointer, KSerializerBuffer, nullptr } from './InteropTypes'
import { InteropNativeModule } from './InteropNativeModule'
import { Disposable } from './ResourceManager'
import { Finalizable } from './Finalizable'

export final class NativeBuffer {
    public data: pointer
    public length: long
    protected finalizable: Finalizable

    constructor(length: long) {
        this(InteropNativeModule._Malloc(length), length, InteropNativeModule._GetMallocFinalizer())
    }

    constructor(data: pointer, length: long, destroy: pointer) {
        this.data = data
        this.length = length
        this.finalizable = new Finalizable(data, destroy)
    }

    public readByte(index:long): int {
        return memory.readInt8(this.data + index)
    }

    public writeByte(index:long, value: int): void {
        memory.writeInt8(this.data + index, value.toByte())
    }
}

export class KBuffer implements Disposable {
    private _buffer: KSerializerBuffer
    private readonly _length: long
    private readonly _owned: boolean
    constructor(length: long) {
       this._buffer = InteropNativeModule._Malloc(length)
       this._length = length
       this._owned = true
    }
    constructor(buffer: KSerializerBuffer, length: long) {
        this._buffer = buffer
        this._length = length
        this._owned = false
    }

    dispose(): void {
        if (this._owned && this._buffer !== nullptr) {
            InteropNativeModule._Free(this._buffer)
            this._buffer = nullptr
        }
    }

    public get buffer(): KSerializerBuffer {
        return this._buffer
    }

    public get length(): long {
        return this._length
    }

    public get(index: long): byte {
        return memory.readInt8(this._buffer + index)
    }
    public set(index: long, value: byte): void {
        memory.writeInt8(this._buffer + index, value)
    }
}
