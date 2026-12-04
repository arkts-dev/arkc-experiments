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

type Choice = "yes" | "no" | undefined;
type Present<T> = NonNullable<T>;

function annotated<U extends Choice>(x: Present<U>): Present<U> { return x; }
function inferred<U extends Choice>(x: Present<U>) { return x; }

function preserve<T extends Choice>(x: Present<T>): Present<T> {
    const a: Present<T> = annotated<T>(x);
    const b: Present<T> = annotated(x);
    const c: Present<T> = inferred<T>(x);
    const d: Present<T> = inferred(x);
    arktest.assertEQ(a, b);
    arktest.assertEQ(c, d);
    return d;
}

function identity<U>(x: Present<U>): Present<U> { return x; }

function pick<U extends string | undefined>(x: Present<U>): U { return x; }

function fromNullable<T extends string | null>(x: Present<T>): Present<T> {
    const explicit = pick<Present<T>>(x);
    const inferred = pick(x);
    arktest.assertEQ(explicit, inferred);
    return inferred;
}

function afterGuard<T>(x: T): Present<T> {
    if (x == null) { throw new Error(); }
    return identity(x);
}

function main() {
    arktest.assertEQ(preserve<Choice>("yes"), "yes");
    arktest.assertEQ(preserve<Choice>("no"), "no");
    arktest.assertEQ(afterGuard<string | null>("value"), "value");
    arktest.assertEQ(fromNullable<string | null>("present"), "present");
}
