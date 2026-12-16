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

import { DirectBuffer } from "./stream"

export class BitBuffer {
    private readonly buffer: DirectBuffer
    private _bitLength: int
    private bitPos: int

    // Read mode: wrap existing DirectBuffer
    constructor(buffer: DirectBuffer) {
        this.buffer = buffer
        this._bitLength = buffer.length() * 8
        this.bitPos = 0
    }

    // Write mode: allocate new DirectBuffer with given byte capacity
    constructor(byteCapacity: int) {
        this.buffer = new DirectBuffer(byteCapacity)
        for (let i = 0; i < byteCapacity; i++)
            this.buffer.writeInt8(i, 0)
        this._bitLength = 0
        this.bitPos = 0
    }

    public get length(): int {
        return this._bitLength
    }

    public get byteLength(): int {
        return (this._bitLength + 7) >>> 3
    }

    public get position(): int {
        return this.bitPos
    }

    public get underlying(): DirectBuffer {
        return this.buffer
    }

    public available(): int {
        return this._bitLength - this.bitPos
    }

    public getBit(index: int): boolean {
        if (index < 0 || index >= this._bitLength)
            throw new RangeError("Bit index out of range: " + index.toString())
        return ((this.buffer.readInt8(index >>> 3) >>> (7 - (index & 7))) & 1) != 0
    }

    public setBit(index: int, value: boolean): void {
        if (index < 0 || index >= this._bitLength)
            throw new RangeError("Bit index out of range: " + index.toString())
        const byteIdx: int = index >>> 3
        const bitMask: int = 1 << (7 - (index & 7))
        const old: int = this.buffer.readInt8(byteIdx)
        if (value)
            this.buffer.writeInt8(byteIdx, old | bitMask)
        else
            this.buffer.writeInt8(byteIdx, old & ~bitMask)
    }

    public readBits(count: int): int {
        if (count <= 0 || count > 32)
            throw new RangeError("Invalid bit count: " + count.toString())
        if (this.bitPos + count > this._bitLength)
            throw new Error("Not enough data: need " + count.toString() +
                " bits, have " + (this._bitLength - this.bitPos).toString())
        let result: int = 0
        for (let i = 0; i < count; i++) {
            const byteIdx: int = (this.bitPos + i) >>> 3
            const bitIdx: int = 7 - ((this.bitPos + i) & 7)
            result = (result << 1) | ((this.buffer.readInt8(byteIdx) >>> bitIdx) & 1)
        }
        this.bitPos += count
        return result
    }

    public writeBits(val: int, count: int): void {
        if (count < 0 || count > 31 || (count < 32 && val >>> count != 0))
            throw new RangeError("Value out of range")
        const byteLen: int = this.buffer.length()
        for (let i = count - 1; i >= 0; i--) {
            const byteIdx: int = this._bitLength >>> 3
            if (byteIdx >= byteLen)
                throw new Error("BitBuffer capacity exceeded")
            if (((val >>> i) & 1) != 0) {
                const bitOffset: int = 7 - (this._bitLength & 7)
                this.buffer.writeInt8(byteIdx, this.buffer.readInt8(byteIdx) | (1 << bitOffset))
            }
            this._bitLength++
        }
    }

    public seek(pos: int): void {
        if (pos < 0 || pos > this._bitLength)
            throw new RangeError("Seek position out of range: " + pos.toString())
        this.bitPos = pos
    }

    public close(): void {
        this.buffer.close()
    }
}
