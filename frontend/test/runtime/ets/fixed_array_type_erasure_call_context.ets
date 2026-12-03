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

type AnyType = Object | (() => void)

function expectType(a?: AnyType): AnyType {
    return a ?? new Object
}

function pack<T extends Object>(...values: FixedArray<T>): FixedArray<T> { return values; }

function packNested<T extends Object>(value: T): FixedArray<Array<T>> { return pack<Array<T>>([value]); }

function rows<F extends () => Object>(value: ReturnType<F>): FixedArray<Array<ReturnType<F>>> {
    return [[value]];
}

function main(): void {
    let r1 = expectType([["a"]][0][0])
    arktest.assertTrue(r1 instanceof String)

    let r2 = expectType(["x"][0])
    arktest.assertTrue(r2 instanceof String)

    arktest.assertEQ(pack<string>("stored")[0], "stored");
    arktest.assertEQ(packNested<string>("nested")[0][0], "nested");

    arktest.assertEQ(rows<() => string>("result")[0][0], "result");
    const words: FixedArray<ReturnType<() => string>> = ["ok"];
    arktest.assertEQ(words[0], "ok");

    let fa: FixedArray<int> = [1, 2, 3]
    arktest.assertEQ(fa[0], 1)

    let fa2: FixedArray<FixedArray<string>> = [["a", "b"], ["c"]]
    arktest.assertEQ(fa2[0][0], "a")

    let p = Promise.race<number>([
        new Promise<number>((resolve): void => { resolve(100) }), 7.0
    ])
    arktest.assertTrue(p instanceof Promise)

    let r: FixedArray<Readonly<string>> = ["x"]
    arktest.assertEQ(r[0], "x")

    let a: FixedArray<Awaited<number>> = [1.0]
    arktest.assertEQ(a[0], 1.0)
}
