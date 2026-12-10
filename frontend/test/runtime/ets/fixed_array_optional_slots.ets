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

function main(): void {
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
    arktest.assertEQ(parsed[0], 2);
    arktest.assertEQ(parsed[1], 3);
    const values: FixedArray<int | undefined> = [2, undefined];
    const erased: FixedArray<Any> = values;
    const writable = copyOf(erased);
    writable[0] = "changed";
    arktest.assertEQ(values[0], 2);
    const cloned = deepcopy(values)!;
    arktest.assertTrue(cloned instanceof FixedArray<int | undefined>);
    arktest.assertEQ(cloned[1], undefined);
    arktest.assertEQ(at(values, 0), 2);
    arktest.assertEQ(at(values, 1), undefined);
    const value = Object.values(values);
    arktest.assertTrue(!Type.of(values).getFixedArrayComponentType()!.isPrimitive());
    arktest.assertEQ(value[0], 2);
    arktest.assertEQ(value[1], undefined);
    arktest.assertEQ(JSON.stringify(values), "[2,null]");
    const booleans: FixedArray<boolean | undefined> = [false, undefined, true];
    arktest.assertEQ(JSON.stringify(booleans), "[false,null,true]");
    const owner = Type.from<WithMethod>();
    const parameters = new FixedArray<Type | undefined>(1);
    // @SuppressWarnings("W369037")
    const signature = parameters as FixedArray<Type>;
    arktest.expectThrow(() => { owner.getInstanceMethod("method", signature); },
                       (error: Error) => error instanceof NullPointerError);
    parameters[0] = Type.PRIMITIVE_INT;
    arktest.assertTrue(owner.getInstanceMethod("method", signature) !== undefined);
}
