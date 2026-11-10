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

/**
 * A pandasm virtual register (v0..vN). Wraps the raw register index so the
 * typed Builder opcodes cannot accidentally pass a bare integer where a
 * register operand belongs.
 */
export class Register {
    static readonly v0: Register = Register.of(0)
    static readonly v1: Register = Register.of(1)
    static readonly v2: Register = Register.of(2)
    static readonly v3: Register = Register.of(3)
    static readonly v4: Register = Register.of(4)
    static readonly v5: Register = Register.of(5)
    static readonly v6: Register = Register.of(6)
    static readonly v7: Register = Register.of(7)
    static readonly v8: Register = Register.of(8)
    static readonly v9: Register = Register.of(9)
    static readonly v10: Register = Register.of(10)
    static readonly v11: Register = Register.of(11)
    static readonly v12: Register = Register.of(12)
    static readonly v13: Register = Register.of(13)
    static readonly v14: Register = Register.of(14)
    static readonly v15: Register = Register.of(15)
    static readonly v16: Register = Register.of(16)
    static readonly v17: Register = Register.of(17)
    static readonly v18: Register = Register.of(18)
    static readonly v19: Register = Register.of(19)

    private index: int

    private constructor(index: int) {
        this.index = index
    }

    static of(index: int): Register {
        return new Register(index)
    }

    toInt(): int {
        return this.index
    }
}
