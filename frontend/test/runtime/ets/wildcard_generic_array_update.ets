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

function preserve<T>(value: T): T { return value; }
function updateElements<T>(values: Array<T>): void {
    for (let index = 0; index < values.length; index++) {
        values[index] = preserve(values[index]);
    }
}
function updateErased(value: Object): void {
    if (value instanceof Array) { updateElements(value); }
}
function main() {
    let values = new Array<int>(); values.push(42);
    updateErased(values);
    arktest.assertEQ(values[0], 42);
    let words = new Array<string>(); words.push("word");
    updateErased(words);
    arktest.assertEQ(words[0], "word");
}
