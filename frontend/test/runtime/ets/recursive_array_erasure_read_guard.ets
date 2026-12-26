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

type RecursiveValue = string | FixedArray<RecursiveValue>;
function wrap(value: RecursiveValue): FixedArray<RecursiveValue> { return [value]; }
function read(values: FixedArray<RecursiveValue>): RecursiveValue { return values[0]; }
function discard(values: FixedArray<RecursiveValue>): void { values[0]; }
function count(...values: FixedArray<Object>): int { return values.length; }
function spread(values: FixedArray<RecursiveValue>): int { return count(...values); }
function overwrite(values: FixedArray<Object>): void { values[0] = new Object(); }
function main(): void {
    let values = wrap("valid");
    arktest.assertEQ(spread(values), 1);
    overwrite(values);
    let caught = false;
    try {
        let result = read(values);
        arktest.assertTrue(false);
    } catch (error) {
        arktest.assertTrue(error instanceof ClassCastError);
        caught = true;
    }
    arktest.assertTrue(caught);
    arktest.expectThrow(() => { discard(values); }, (error) => error instanceof ClassCastError);
    arktest.expectThrow(() => { spread(values); }, (error) => error instanceof ClassCastError);
}
