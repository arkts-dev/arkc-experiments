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

module typed_iterator_loop

class Steps implements Iterator<int | undefined> {
    calls: int = 0;

    next(): IteratorResult<int | undefined> {
        this.calls++;
        if (this.calls == 1) { return new IteratorResult<int | undefined>(false, undefined); }
        if (this.calls == 2) { return new IteratorResult<int | undefined>(false, 7); }
        return new IteratorResult<int | undefined>(true, 99);
    }
}

class Source implements Iterable<int | undefined> {
    opens: int = 0;
    steps = new Steps();

    $_iterator(): Iterator<int | undefined> {
        this.opens++;
        return this.steps;
    }
}

function collect(source: Source, stop: boolean): int {
    const factors: ValueArray<int> = [2, 3];
    let value: int | undefined = 0;
    let first = 0;
    outer: for (value of source) {
        for (const factor of factors) {
            if (value === undefined) { continue outer; }
            first += value * factor;
            if (stop) { break outer; }
        }
    }
    return first;
}

function compareLoopCaptures(): void {
    const classic: Array<() => int> = [];
    for (let i = 0; i < 4; i++) {
        const read = (): int => i;
        i++;
        classic.push(read);
    }
    arktest.assertEQ(classic[0](), 0);
    arktest.assertEQ(classic[1](), 2);

    const iteration: Array<() => int> = [];
    for (let value of [0, 2]) {
        const read = (): int => value;
        value++;
        iteration.push(read);
    }
    arktest.assertEQ(iteration[0](), 1);
    arktest.assertEQ(iteration[1](), 3);
}

let last: int = 0;

function main(): void {
    for (last of [1, 2, 3]) {}
    arktest.assertEQ(last, 3);
    compareLoopCaptures();
    const complete = new Source();
    arktest.assertEQ(collect(complete, false), 35);
    arktest.assertEQ(complete.opens, 1);
    arktest.assertEQ(complete.steps.calls, 3);

    const interrupted = new Source();
    arktest.assertEQ(collect(interrupted, true), 14);
    arktest.assertEQ(interrupted.opens, 1);
    arktest.assertEQ(interrupted.steps.calls, 2);
}
