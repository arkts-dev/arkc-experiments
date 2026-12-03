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

// Keep the union at a function boundary so checking cannot select a single alternative.
type TupleOrText = [Int, String] | String;

function render(value: TupleOrText): string {
    let first = "";
    for (let item: Any of value) {
        first += item;
    }
    let second = "";
    for (let item: Any of value) {
        second += item;
    }
    arktest.assertEQ(first, second);
    if (value instanceof String) {
        arktest.assertEQ(first, value);
    } else {
        arktest.assertEQ(first, value[0].toString() + value[1]);
    }
    return first;
}

function renderTuple(value: [Int, String]): string {
    let result = "";
    for (let item: Any of value) {
        result += item;
    }
    arktest.assertEQ(result, value[0].toString() + value[1]);
    return result;
}

class Words { $_iterator(): Iterator<string> { return ["first"].values(); } }

function first(value: [Int, String] | Words): Any {
    const expected = (value.$_iterator() as Iterator<Any>).next().value;
    for (const item of value) {
        arktest.assertEQ(item, expected);
        return item;
    }
    return undefined;
}

function main() {
    let tuple: [Int, String] = [7, "tail"];
    arktest.assertEQ(render(tuple), "7tail");
    arktest.assertEQ(render("text"), "text");
    arktest.assertEQ(renderTuple(tuple), "7tail");
    arktest.assertEQ(first(tuple), 7);
    arktest.assertEQ(first(new Words()), "first");
}
