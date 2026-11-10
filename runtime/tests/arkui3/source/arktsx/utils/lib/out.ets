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

export class OutI8 {
    private box: ValueArray<byte>
    constructor() {
        this.box = new ValueArray<byte>(1);
    }
    get(): byte {
        return this.box[0]!
    }
    set(val:byte):void {
        this.box[0] = val
    }
    toBuffer(): ValueArray<byte> {
        return this.box
    }
}
export class OutI16 {
    private box: ValueArray<short>
    constructor() {
        this.box = new ValueArray<short>(1);
    }
    get(): short {
        return this.box[0]!
    }
    set(val:short):void {
        this.box[0] = val
    }
    toBuffer(): ValueArray<short> {
        return this.box
    }
}
export class OutI32 {
    private box: ValueArray<int>
    constructor() {
        this.box = new ValueArray<int>(1);
    }
    get(): int {
        return this.box[0]!
    }
    set(val:int):void {
        this.box[0] = val
    }
    toBuffer(): ValueArray<int> {
        return this.box
    }
}
export class OutI64 {
    private box: ValueArray<long>
    constructor() {
        this.box = new ValueArray<long>(1);
    }
    get(): long {
        return this.box[0]!
    }
    set(val:long):void {
        this.box[0] = val
    }
    toBuffer(): ValueArray<long> {
        return this.box
    }
}
export class OutF32 {
    private box: ValueArray<float>
    constructor() {
        this.box = new ValueArray<float>(1);
    }
    get(): float {
        return this.box[0]!
    }
    set(val:float):void {
        this.box[0] = val
    }
    toBuffer(): ValueArray<float> {
        return this.box
    }
}
export class OutF64 {
    private box: ValueArray<double>
    constructor() {
        this.box = new ValueArray<double>(1);
    }
    get(): double {
        return this.box[0]!
    }
    set(val:double):void {
        this.box[0] = val
    }
    toBuffer(): ValueArray<double> {
        return this.box
    }
}

export class OutBoolean {
    private box: ValueArray<byte>
    constructor() {
        this.box = new ValueArray<byte>(1);
    }
    get(): boolean {
        return this.box[0] !== 0
    }
    set(val:boolean):void {
        this.box[0] = (val ? 1 : 0)
    }
    toBuffer(): ValueArray<byte> {
        return this.box
    }
}

/**
  * Only for primitive types
  */
export class Out {

    static createBoolean(): OutBoolean {
      return new OutBoolean()
    }
    static createI8(): OutI8 {
      return new OutI8()
    }
    static createI16(): OutI16 {
      return new OutI16()
    }
    static createI32(): OutI32 {
      return new OutI32()
    }
    static createI64(): OutI64 {
      return new OutI64()
    }
    static createF32(): OutF32 {
      return new OutF32()
    }
    static createF64(): OutF64 {
      return new OutF64()
    }
}
