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

class Logged extends Array<int> {
    visits: int = 0;
    override forEach(callback: (value: int, index: int, array: Array<int>) => void): void {
        this.visits++;
        super.forEach(callback);
    }
}

function checkValue(value: int): void { arktest.assertEQ(value, 3); }
function visit(values: ReadonlyArray<int>): void {
    values.forEach(checkValue);
    values.forEach((value, index) => arktest.assertEQ(value, values[index]));
}

function main() {
    const values = new Logged();
    values.push(2);
    values.forEach((value, index, array) => { array[index] = value + 1; });
    visit(values);
    arktest.assertEQ(values.visits, 3);
}
