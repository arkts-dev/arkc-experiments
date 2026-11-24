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

class CallbackStore<T> {
    private values: Array<T | undefined> = new Array<T | undefined>();
    constructor(value: T) { this.values.push(value); }
    update(callback: (value: T) => T): T {
        this.values[0] = callback(this.values[0] as T);
        return this.values[0] as T;
    }
    test(callback: (value: T) => boolean): boolean {
        let flags = new boolean[1](false);
        flags[0] = callback(this.values[0] as T);
        return flags[0];
    }
}
function main(): void {
    let calls = 0;
    let numbers = new CallbackStore<Int>(41);
    arktest.assertEQ(numbers.update((value: Int): Int => { calls++; return value + 1; }), 42);
    arktest.assertTrue(numbers.test((value: Int): boolean => value == 42));
    arktest.assertEQ(calls, 1);
    let words = new CallbackStore<string>("kept");
    arktest.assertEQ(words.update((value: string): string => value + "!"), "kept!");
    arktest.assertTrue(words.test((value: string): boolean => value == "kept!"));
}
