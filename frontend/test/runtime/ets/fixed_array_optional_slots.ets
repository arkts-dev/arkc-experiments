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

import { Type } from "arkruntime";

class WithMethod { method(x: int): void {} }

function checkAllocationIdentity(): void {
    const original = new FixedArray<int>(40, 0);
    for (let i = 0; i < original.length; ++i) {
        original[i] = original.length - i;
    }
    const copied = copyOf(original);
    const sliced = slice(original, 2, 8);
    arktest.assertEQ(Type.of(copied), Type.of(original));
    arktest.assertEQ(Type.of(sliced), Type.of(original));
    arktest.assertEQ(sliced.length, 6);
    arktest.assertEQ(sliced[0], 38);
    // Long enough to exercise the scratch allocations in both merge sorts.
    arr_sort_stable(copied, 0, copied.length, (a: int, b: int): int => a - b);
    sort_stable<int>(original, 0, original.length, (a: int, b: int): int => a - b);
    for (let i = 0; i < original.length; ++i) {
        arktest.assertEQ(copied[i], i + 1);
        arktest.assertEQ(original[i], i + 1);
    }
}

class ShrinkingArray extends Array<int> {
    private reads: int = 0;

    constructor() { super(8, 9); }

    override get length(): int { return this.reads++ == 0 ? 2 : 1; }
}

function checkConcatDoesNotPublishUnfilledArray(): void {
    const source: FixedArray<int> = [7];
    const shrinking: ArrayLike<int> = new ShrinkingArray();
    arktest.expectThrow(() => { concat(source, shrinking); },
        (error) => error instanceof RangeError && error.message === "Array length changed during concat");
    const resizable: int[] = [7];
    const primitive: ValueArray<int> = [7];
    arktest.expectThrow(() => { resizable.concat(new ShrinkingArray()); },
        (error) => error instanceof RangeError);
    arktest.expectThrow(() => { concat(primitive, new ShrinkingArray()); },
        (error) => error instanceof RangeError);
    const stable: ArrayLike<int> = new Array<int>(8, 9);
    const result = concat(source, stable);
    arktest.assertEQ(Type.of(result), Type.of(source));
    arktest.assertEQ(result.length, 3);
    arktest.assertEQ(result[0], 7);
    arktest.assertEQ(result[1], 8);
    arktest.assertEQ(result[2], 9);
}

function main(): void {
    checkAllocationIdentity();
    checkConcatDoesNotPublishUnfilledArray();
    const dense: FixedArray<int> = [2, 3];
    let sum = 0;
    forEach(dense, (n: int) => { sum += n; });
    arktest.assertEQ(sum, 5);
    const incremented: FixedArray<int> = map(dense, (n: int): int => n + 1);
    arktest.assertEQ(incremented[0], 3);
    const boxedType = Type.of(dense);
    arktest.assertTrue(!boxedType.getFixedArrayComponentType()!.isPrimitive());
    const primitives: ValueArray<int> = [2, 3];
    const primitiveType = Type.of(primitives);
    arktest.assertTrue(primitiveType.getFixedArrayComponentType()!.isPrimitive());
    const parsed = JSON.parse<ValueArray<int>>("[2,3]", primitiveType)!;
    arktest.assertEQ(Type.of(parsed), primitiveType);
    const parsedBoxed = JSON.parse<FixedArray<int>>("[2,3]", boxedType)!;
    arktest.assertEQ(Type.of(parsedBoxed), boxedType);
    arktest.assertEQ(parsedBoxed[0], 2);
    arktest.assertEQ(parsedBoxed[1], 3);
    const clonedPrimitive = deepcopy(primitives)!;
    arktest.assertEQ(Type.of(clonedPrimitive), primitiveType);
    arktest.assertTrue(clonedPrimitive !== primitives);
    arktest.assertEQ(clonedPrimitive[1], 3);
    arktest.assertEQ(parsed[0], 2);
    arktest.assertEQ(parsed[1], 3);
    const values: FixedArray<int | undefined> = [2, undefined];
    const erased: FixedArray<Any> = values;
    const writable = copyOf(erased);
    writable[0] = "changed";
    arktest.assertEQ(values[0], 2);
    const cloned = deepcopy(values)!;
    arktest.assertTrue(cloned instanceof FixedArray<int | undefined>);
    arktest.assertEQ(Type.of(cloned), Type.of(values));
    arktest.assertTrue(cloned !== values);
    arktest.assertEQ(cloned[1], undefined);
    arktest.assertEQ(at(values, 0), 2);
    arktest.assertEQ(at(values, 1), undefined);
    arktest.assertTrue(!Type.of(values).getFixedArrayComponentType()!.isPrimitive());
    arktest.assertEQ(erased[0], 2);
    arktest.assertEQ(erased[1], undefined);
    arktest.assertEQ(JSON.stringify(values), "[2,null]");
    const booleans: FixedArray<boolean | undefined> = [false, undefined, true];
    arktest.assertEQ(JSON.stringify(booleans), "[false,null,true]");
    const owner = Type.from<WithMethod>();
    const parameters = new FixedArray<Type | undefined>(1);
    // @SuppressWarnings("W369037")
    const signature = parameters as FixedArray<Type>;
    arktest.expectThrow(() => { owner.getInstanceMethod("method", signature); },
                       (error) => error instanceof NullPointerError);
    parameters[0] = Type.PRIMITIVE_INT;
    arktest.assertTrue(owner.getInstanceMethod("method", signature) !== undefined);
}
