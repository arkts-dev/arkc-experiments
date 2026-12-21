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

module typed_rest_array
import { Function1 } from "arkruntime";
function fixed(...xs: FixedArray<string>): FixedArray<string> { return xs; }
function mutableRest(...xs: Array<string>): Array<string> {
    xs.push("added");
    return xs;
}
function readonlyRest(...xs: readonly string[]): readonly string[] { return xs; }
function generic<T>(x: T): T {
    const fn = (...xs: Array<T>): T => xs[0];
    return fn(x);
}
function primitive(...xs: ValueArray<char>): char { return xs[0]; }

class Reader {
    read<T>(x: int, ...pair: [T, T]): T { return x == 0 ? pair[0] : pair[1]; }
}

function tupleRest(captured: string): void {
    const method = new Reader().read<string>;
    arktest.assertEQ(method(1, "one", "two"), "two");
    const second = (x: int, ...pair: [string, int]): string => captured + pair[0] + (x + pair[1]).toString();
    arktest.assertEQ(second(1, "x", 2), "basex3");
}

class RestForwarder<T> extends Array<T> {
    override toSpliced(start: int, count: int, ...items: FixedArray<T>): Array<T> {
        return super.toSpliced(start, count, ...items);
    }
}

function main(): void {
    const forwarder = new RestForwarder<string>();
    forwarder.push("first", "last");
    const result = forwarder.toSpliced(1, 0, "inserted");
    arktest.assertEQ(result.length, 3);
    arktest.assertEQ(result[1], "inserted");
    arktest.assertEQ(forwarder.length, 2);

    tupleRest("base");
    const f = fixed;
    const mutable = mutableRest;
    const r = readonlyRest;
    const p = primitive;
    arktest.assertEQ(mutable("one")[1], "added");
    arktest.assertEQ(r("one", "two").length, 2);
    arktest.assertEQ(generic<string>("generic"), "generic");
    arktest.assertEQ(p.unsafeCall(c'\uffff'), c'\uffff');
    arktest.expectThrow(() => { p.unsafeCall(1); }, (e) => e instanceof ClassCastError);
    // @SuppressWarnings("unchecked-cast")
    const raw = f as Function1<Any, Any>;
    const array: FixedArray<Any> = ["original"];
    // @SuppressWarnings("unchecked-cast")
    const a = raw.invoke(array) as FixedArray<string>;
    // @SuppressWarnings("unchecked-cast")
    const b = raw.invoke(array) as FixedArray<string>;
    a[0] = "changed";
    arktest.assertEQ(array[0], "original");
    arktest.assertEQ(b[0], "original");
    arktest.assertTrue(f() !== f());
    const missing: FixedArray<Any> = ["yes", undefined, 7];
    const wrong: FixedArray<Any> = ["yes", 7, undefined];
    arktest.expectThrow(() => { raw.invoke(missing); },
        (e) => e instanceof ClassCastError && e.message.startsWith("undefined"));
    arktest.expectThrow(() => { raw.invoke(wrong); },
        (e) => e instanceof ClassCastError && !e.message.startsWith("undefined"));
    arktest.expectThrow(() => { raw.invoke("wrong container"); }, (e) => e instanceof ClassCastError);
}
