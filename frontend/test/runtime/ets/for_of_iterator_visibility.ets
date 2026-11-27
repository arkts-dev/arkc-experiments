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

class PrivateIterator<T> implements Iterator<T> {
    private index: int = 0;
    private values: T[];
    constructor(values: T[]) { this.values = values; }

    private $_iterator(): Iterator<T> {
        this.index = 0;
        return this;
    }

    next(): IteratorResult<T> {
        const done = this.index >= this.values.length;
        return new IteratorResult<T>(done, done ? undefined : this.values[this.index++]);
    }

    collect(): T[] {
        const result: T[] = [];
        for (const value of this) { result.push(value); }
        return result;
    }

    collector(): () => T[] {
        return () => {
            const result: T[] = [];
            for (const value of this) { result.push(value); }
            return result;
        };
    }
}

abstract class ProtectedIterator implements Iterator<string> {
    protected $_iterator() { return this; }
    abstract next(): IteratorResult<string>;
}

class DerivedIterator extends ProtectedIterator {
    private index: int = 0;
    private values: string[] = ["a", "bc"];

    next(): IteratorResult<string> {
        const done = this.index >= this.values.length;
        return new IteratorResult<string>(done, done ? undefined : this.values[this.index++]);
    }

    collect(): string {
        let result = "";
        for (const value of this) { result += value; }
        return result;
    }
}

function main(): void {
    const iterator = new PrivateIterator<string>(["first", "second"]);
    const first = iterator.collect();
    arktest.assertEQ(first.length, 2);
    arktest.assertEQ(first[0], "first");
    arktest.assertEQ(first[1], "second");
    const closure = iterator.collector();
    const second = closure();
    arktest.assertEQ(second.length, 2);
    arktest.assertEQ(second[0], "first");
    arktest.assertEQ(second[1], "second");
    arktest.assertEQ(new DerivedIterator().collect(), "abc");
}
