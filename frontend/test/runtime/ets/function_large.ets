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

import { Function15, FunctionN } from "arkruntime";

type Sixteen = (p0: int, p1: int, p2: int, p3: int, p4: int, p5: int, p6: int, p7: int, p8: int, p9: int, p10: int, p11: int, p12: int, p13: int, p14: int, p15: int) => int;
type Seventeen = (p0: int, p1: int, p2: int, p3: int, p4: int, p5: int, p6: int, p7: int, p8: int, p9: int, p10: int, p11: int, p12: int, p13: int, p14: int, p15: int, p16: int) => int;

function checkUnion(value: Any): void {
    arktest.assertEQ(value as (Sixteen | Seventeen | null | undefined), value);
}
function rejectWrongArity(value: Any): void {
    try {
        value as (Seventeen | string | null);
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
    }
}

function bound<T extends Sixteen>(value: Object): void {
    try {
        value as T;
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
    }
}

function boundaries(shorter: Object, longer: Object): void {
    arktest.assertTrue(shorter instanceof FunctionN);
    arktest.assertFalse(shorter instanceof Function15);
    checkUnion(shorter);
    checkUnion(longer);
    checkUnion(null);
    checkUnion(undefined);
    rejectWrongArity(shorter);
    bound<Sixteen>(longer);
    const a = shorter as Sixteen;
    const b = longer as Seventeen;
    arktest.assertEQ(a(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15), 15);
    arktest.assertEQ(b(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16), 16);
    try {
        shorter as Seventeen;
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
    }
    try {
        longer as Sixteen;
        arktest.assertTrue(false);
    } catch (e) {
        arktest.assertTrue(e instanceof ClassCastError);
    }
    const fn = shorter as FunctionN<Any>;
    arktest.assertEQ(fn.arity, 16);
    for (let count of [15, 17]) {
        try {
            fn.invoke(new FixedArray<Any>(count));
            arktest.assertTrue(false);
        } catch (e) {
            arktest.assertTrue(e instanceof RangeError);
        }
    }
    arktest.assertEQ(fn.unsafeCall(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16), 15);
}
function main(): void {
    boundaries((p0: int, p1: int, p2: int, p3: int, p4: int, p5: int, p6: int, p7: int, p8: int, p9: int, p10: int, p11: int, p12: int, p13: int, p14: int, p15: int) => p15,
               (p0: int, p1: int, p2: int, p3: int, p4: int, p5: int, p6: int, p7: int, p8: int, p9: int, p10: int, p11: int, p12: int, p13: int, p14: int, p15: int, p16: int) => p16);
    const rest = (p0: int, p1: int, p2: int, p3: int, p4: int, p5: int, p6: int, p7: int, p8: int, p9: int, p10: int, p11: int, p12: int, p13: int, p14: int, ...xs: FixedArray<int>) => p14 + xs.length;
    arktest.assertTrue((rest as Object) instanceof FunctionN);
    arktest.assertEQ(rest(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16), 16);
    arktest.assertEQ(rest.unsafeCall(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14), 14);
}
