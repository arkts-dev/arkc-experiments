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

module typed_nonnull

class Source {
    reads: int = 0;
    current: int | null | undefined;
    get value(): int | null | undefined {
        this.reads++;
        return this.current;
    }
}

function read(source: Source): int { return source.value!; }
function discard(source: Source): void { source.value!; }
function require<T extends Object>(value: T | undefined): T { return value!; }
function select(source: Source, enabled: boolean): int { return enabled ? source.value! : 9; }
function recovered(value: int | undefined, enabled: boolean): int {
    if (value === undefined) {
        return enabled ? value! : 7;
    }
    return value;
}

function main(): void {
    const source = new Source();
    arktest.assertEQ(select(source, false), 9);
    arktest.assertEQ(source.reads, 0);
    arktest.expectThrow(() => { discard(source); }, e => e instanceof NullPointerError);
    arktest.assertEQ(source.reads, 1);
    source.current = null;
    arktest.expectThrow(() => { read(source); }, e => e instanceof NullPointerError);
    arktest.assertEQ(source.reads, 2);
    source.current = 12;
    arktest.assertEQ(read(source), 12);
    arktest.assertEQ(source.reads, 3);
    arktest.assertTrue(require<Source>(source) === source);
    arktest.expectThrow(() => { require<Source>(undefined); }, e => e instanceof NullPointerError);
    arktest.assertEQ(recovered(undefined, false), 7);
    arktest.expectThrow(() => { recovered(undefined, true); }, e => e instanceof NullPointerError);
}
