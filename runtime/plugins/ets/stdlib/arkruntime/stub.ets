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

module arkruntime part

@annotation.InternalAPI
export namespace stub {
    // Allocate an array of the exact runtime array type. Callers initialize its elements.
    export native function allocateFixedArray(type: Type, length: int): Object;

    // FunctionN shares a descriptor across arities. Casts query the receiver once,
    // including when several different arities are allowed by a union.
    export function functionArity(value: FunctionN<Any>): int {
        return value.arity;
    }

    export function throwFunctionArityError(): void {
        throw new ClassCastError("Wrong function arity");
    }

    // Dynamic calls supply individual arguments. The last invocation slot of
    // an open rest function holds the arguments after the declared prefix.
    export function packArguments(args: FixedArray<Any>, required: int, fixed: int, rest: boolean): FixedArray<Any> {
        if (args.length < required) { throw new ArgumentsUnderapplicationError(); }
        if (!rest && args.length == fixed) { return args; }
        let result = new FixedArray<Any>(rest ? fixed + 1 : fixed);
        for (let i = 0; i < fixed && i < args.length; i++) {
            result[i] = args[i];
        }
        if (rest) {
            let tail = new FixedArray<Any>(args.length > fixed ? args.length - fixed : 0);
            for (let i = 0; i < tail.length; i++) {
                tail[i] = args[fixed + i];
            }
            result[fixed] = tail;
        }
        return result;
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
