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

function restLength<F extends (...values: ValueArray<int>) => int>(f: F, source: ValueArray<int>): int {
    return f(...source);
}

function overwrite(...xs: FixedArray<Object>): void { xs[0] = new Object(); }

function main() {
    const echo = (...values: ValueArray<int>): ValueArray<int> => values;
    const source: ValueArray<int> = [2, 3];
    arktest.assertEQ(echo(4)[0], 4);
    arktest.assertEQ(echo().length, 0);
    const copy = echo(...source);
    arktest.assertEQ(copy[1], 3);
    copy[0] = 9;
    arktest.assertEQ(source[0], 2);
    const widen = (...values: ValueArray<double>): ValueArray<double> => values;
    arktest.assertEQ(widen(...source)[1], 3.0);
    const strings: FixedArray<string> = ["original"];
    const acceptsStrings: (...xs: FixedArray<string>) => void = overwrite;
    acceptsStrings(...strings);
    arktest.assertEQ(strings[0], "original");
    const count = (...values: ValueArray<int>): int => values.length;
    arktest.assertEQ(restLength(count, source), 2);
}
