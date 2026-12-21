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

module typed_coalescing

let trace: int = 0;

class Source {
    private value: int | null | undefined;
    constructor(value: int | null | undefined) { this.value = value; }
    get current(): int | null | undefined {
        trace = trace * 10 + 1;
        return this.value;
    }
}

function fallback(fail: boolean): int {
    trace = trace * 10 + 2;
    if (fail) { throw new Error("missing"); }
    return 17;
}

function read(source: Source, fail: boolean): int {
    return source.current ?? fallback(fail);
}

function orElse<T>(item: T | undefined, other: T): T {
    return item ?? other;
}

function main(): void {
    arktest.assertEQ(read(new Source(0), true), 0);
    arktest.assertEQ(trace, 1);
    trace = 0;
    arktest.assertEQ(read(new Source(null), false), 17);
    arktest.assertEQ(trace, 12);
    trace = 0;
    try {
        read(new Source(undefined), true);
    } catch (e) {
        arktest.assertEQ(e.message, "missing");
        trace = trace * 10 + 3;
    }
    arktest.assertEQ(trace, 123);
    arktest.assertEQ(orElse<string>("", "other"), "");
    arktest.assertEQ(orElse<int>(undefined, 7), 7);
}
