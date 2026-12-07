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

function makeReader(s: string): () => string {
    if (s === "stop") { throw new Error(); }
    return () => s;
}

function present<T>(value: T) {
    if (value == null) { throw new Error(); }
    return value;
}

interface A { a(): int }
interface B { b(): int }
class Both implements A, B {
    a(): int { return 1; }
    b(): int { return 2; }
}
class Evidence<T> {
    value: T;
    constructor(value: T) { this.value = value; }
}
function wrap<T>(x: T): Evidence<T> { return new Evidence<T>(x); }

function readBoth(x: Object): int {
    if (x instanceof A && x instanceof B) {
        const evidence = wrap(x);
        return evidence.value.a() + evidence.value.b();
    }
    return 0;
}

function main() {
    arktest.assertEQ(makeReader("keep")(), "keep");
    const word: string = present<string | undefined>("ok");
    arktest.assertEQ(word, "ok");
    arktest.assertEQ(readBoth(new Both()), 3);
}
