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

package arkruntime;

@annotation.InternalAPI
export namespace stub {
    // Allocate an array of the exact runtime array type. Callers initialize its elements.
    export native function allocateFixedArray(type: Type, length: int): Object;

    /**
     * Creates an array of the original type with the specified elements prepended.
     *
     * @param { FixedArray<Any> } original The original FixedArray
     * @param { FixedArray<Any> } front The FixedArray to prepend
     * @returns { FixedArray<Any> } A new FixedArray containing the prepended elements
     */
    export function prependElements(original: FixedArray<Any>, front: FixedArray<Any>): FixedArray<Any> {
        let res = allocateFixedArray(Type.of(original), original.length + front.length) as FixedArray<Any>
        for (let i: int = 0; i < front.length; ++i) {
            res[i] = front[i]
        }
        for (let i: int = 0; i < original.length; ++i) {
            res[i + front.length] = original[i]
        }
        return res
    }

    /**
     * Creates an array of the original type with the specified elements removed from the front.
     *
     * @param { FixedArray<Any> } original The original FixedArray
     * @param { int } count The number of elements to remove from the front
     * @returns { FixedArray<Any> } A new FixedArray with the specified elements removed
     */
    export function dropFrontElements(original: FixedArray<Any>, count: int): FixedArray<Any> {
        let res = allocateFixedArray(Type.of(original), original.length - count) as FixedArray<Any>
        for (let i: int = count; i < original.length; ++i) {
            res[i - count] = original[i]
        }
        return res
    }

    // String concatenation accepts the full Any domain, including null and undefined.
    export function stringifyAny(a: Any): String {
        if (a instanceof Object) {
            return a.toString();
        }
        if (a === undefined) {
            return "undefined";
        }
        if (a === null) {
            return "null";
        }
        throw createNeverError();
    }

    export function createNeverError(): Error {
        return new NeverError("unreachable: never");
    }

    export function toValueArray(arr: FixedArray<boolean>): ValueArray<boolean> {
        let result = new ValueArray<boolean>(arr.length)
        for (let i = 0; i < arr.length; ++i) {
            result[i] = arr[i]
        }
        return result
    }

    export function toFixedArray(arr: ValueArray<boolean>): FixedArray<boolean> {
        return [...arr]
    }

    export function toValueArray(arr: FixedArray<byte>): ValueArray<byte> {
        let result = new ValueArray<byte>(arr.length)
        for (let i = 0; i < arr.length; ++i) {
            result[i] = arr[i]
        }
        return result
    }

    export function toFixedArray(arr: ValueArray<byte>): FixedArray<byte> {
        return [...arr]
    }

    export function toValueArray(arr: FixedArray<char>): ValueArray<char> {
        let result = new ValueArray<char>(arr.length)
        for (let i = 0; i < arr.length; ++i) {
            result[i] = arr[i]
        }
        return result
    }

    export function toFixedArray(arr: ValueArray<char>): FixedArray<char> {
        return [...arr]
    }

    export function toValueArray(arr: FixedArray<short>): ValueArray<short> {
        let result = new ValueArray<short>(arr.length)
        for (let i = 0; i < arr.length; ++i) {
            result[i] = arr[i]
        }
        return result
    }

    export function toFixedArray(arr: ValueArray<short>): FixedArray<short> {
        return [...arr]
    }

    export function toValueArray(arr: FixedArray<int>): ValueArray<int> {
        let result = new ValueArray<int>(arr.length)
        for (let i = 0; i < arr.length; ++i) {
            result[i] = arr[i]
        }
        return result
    }

    export function toFixedArray(arr: ValueArray<int>): FixedArray<int> {
        return [...arr]
    }

    export function toValueArray(arr: FixedArray<long>): ValueArray<long> {
        let result = new ValueArray<long>(arr.length)
        for (let i = 0; i < arr.length; ++i) {
            result[i] = arr[i]
        }
        return result
    }

    export function toFixedArray(arr: ValueArray<long>): FixedArray<long> {
        return [...arr]
    }

    export function toValueArray(arr: FixedArray<float>): ValueArray<float> {
        let result = new ValueArray<float>(arr.length)
        for (let i = 0; i < arr.length; ++i) {
            result[i] = arr[i]
        }
        return result
    }

    export function toFixedArray(arr: ValueArray<float>): FixedArray<float> {
        return [...arr]
    }

    export function toValueArray(arr: FixedArray<double>): ValueArray<double> {
        let result = new ValueArray<double>(arr.length)
        for (let i = 0; i < arr.length; ++i) {
            result[i] = arr[i]
        }
        return result
    }



    export function toFixedArray(arr: ValueArray<double>): FixedArray<double> {
        return [...arr]
    }


    /**
     * Static method that converts primitive boolean to boxed version
     *
     * @returns { Boolean } The boxed Boolean object representing the input value
     * @since 24
     */
    export function valueOf(b: boolean): Boolean {
        if (b) {
            return Boolean.TRUE;
        };
        return Boolean.FALSE;
    }

    /**
     * Returns boxed representation of the primitive
     *
     * @param { byte } value value to box
     * @returns { Byte } boxed value
     * @since 24
     */
    export function valueOf(value: byte): Byte {
        return new Byte(value);
    }

        /**
     * Returns boxed representation of the primitive
     * @param { short } value value to box
     * @returns { short } boxed value
     * @since 24
     */
    export function valueOf(value: short): Short {
        return new Short(value);
    }

    /**
     * Returns boxed representation of the primitive
     * @param { int } value value to box
     * @returns { int } boxed value
     * @since 24
     */
    export function valueOf(value: int): Int {
        return new Int(value);
    }

    /**
     * Returns boxed representation of the primitive
     * @param { long } value value to box
     * @returns { long } boxed value
     * @since 24
     */
    export function valueOf(value: long): Long {
        return new Long(value);
    }

    /**
     * Returns boxed representation of the primitive
     * @param { float } value value to box
     * @returns { float } boxed value
     * @since 24
     */
    export function valueOf(value: float): Float {
        return new Float(value);
    }

    /**
     * Returns boxed representation of the primitive
     * @param { double } value value to box
     * @returns { double } boxed value
     * @since 24
     */
    export function valueOf(value: double): Double {
        return new Double(value);
    }

}
