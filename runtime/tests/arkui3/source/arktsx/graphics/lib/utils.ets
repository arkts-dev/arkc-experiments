/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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
import { pointer } from '@koalaui/interop'

export namespace InteropUtils {
    export namespace UnsafeCast {
        export function float32ToInt32(val:float): int {
            const buffer = new ArrayBuffer(4)
            const f32 = new Float32Array(buffer)
            f32[0] = val
            const i32 = new Int32Array(buffer)
            return i32[0].toInt()
        }
        export function int32ToFloat32(val:int): float {
            const buffer = new ArrayBuffer(4)
            const i32 = new Int32Array(buffer)
            i32[0] = val
            const f32 = new Float32Array(buffer)
            return f32[0].toFloat()
        }
        export function float64ToInt64(val:double): long {
            const buffer = new ArrayBuffer(8)
            const f64 = new Float64Array(buffer)
            f64[0] = val
            const i32 = new Int32Array(buffer)
            const lo = i32[0].toLong() & 0xFFFFFFFF
            const hi = i32[1].toLong() & 0xFFFFFFFF
            return lo | (hi << 32)
        }
        export function int64ToFloat64(val:long): double {
            const buffer = new ArrayBuffer(8)
            const i32 = new Int32Array(buffer)
            i32[0] = (val & 0xFFFFFFFF).toInt()
            i32[1] = ((val >> 32) & 0xFFFFFFFF).toInt()
            const f64 = new Float64Array(buffer)
            return f64[0].toDouble()
        }
    }

    export function maybeFromPointer<T>(ptr:pointer, ctor:(ptr:pointer) => T): T | undefined {
        if (ptr === 0) {
            return undefined;
        }
        return ctor(ptr);
    }
}
