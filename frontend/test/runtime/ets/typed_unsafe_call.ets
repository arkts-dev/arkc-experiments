/*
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

module typed_unsafe_call

import { FunctionN } from "arkruntime";

namespace stub {
    export function packArguments(args: FixedArray<Any>, required: int, fixed: int, rest: boolean): FixedArray<Any> {
        throw new Error("selected a source declaration");
    }
}

function main(): void {
    const required = (a: int): int => a;
    arktest.assertEQ(required.unsafeCall(1, 2), 1);
    arktest.expectThrow(() => { required.unsafeCall(); }, (e) => e instanceof ArgumentsUnderapplicationError);

    const optional = (a: int = 7, b: int = 8): int => a * 10 + b;
    arktest.assertEQ(optional.unsafeCall(), 78);
    arktest.assertEQ(optional.unsafeCall(undefined, 3), 73);
    arktest.assertEQ(optional.unsafeCall(1, 2, 99), 12);

    const rest = (head: int, ...tail: FixedArray<Any>): int => head * 10 + tail.length;
    arktest.assertEQ(rest.unsafeCall(5), 50);
    arktest.assertEQ(rest.unsafeCall(5, "x", undefined), 52);
    arktest.expectThrow(() => { rest.unsafeCall(); }, (e) => e instanceof ArgumentsUnderapplicationError);

    const packed = (a: int, b: int, c: int, d: int, e: int, f: int, g: int, h: int, i: int, j: int, k: int,
                    l: int, m: int, n: int, o: int, p: int = 42): int => a + p;
    const raw = packed as FunctionN<Any>;
    arktest.assertEQ(raw.arity, 16);
    arktest.assertEQ(raw.unsafeCall(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15), 43);
    arktest.assertEQ(raw.unsafeCall(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17), 17);
    arktest.expectThrow(() => { raw.unsafeCall(1); }, (e) => e instanceof ArgumentsUnderapplicationError);
    arktest.expectThrow(() => { raw.invoke(new FixedArray<Any>(15)); }, (e) => e instanceof RangeError);
}
