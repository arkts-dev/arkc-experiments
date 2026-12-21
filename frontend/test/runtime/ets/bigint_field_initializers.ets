/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

let top: bigint = 7n;
const topConstant = 9n;
let initializerOrder = 0;

function record(value: bigint, digit: int): bigint {
    initializerOrder = 10 * initializerOrder + digit;
    return value;
}

class Values {
    static label: string = "field metadata";
    static count: int = 11;
    static base: bigint = 9007199254740993n;
    static derived: bigint = record(Values.base, 1);
    instance: bigint = 19n;
    observed: bigint = record(23n, 2);
    erased: Any = 23n;
}

function main(): void {
    arktest.assertTrue(top === 7n);
    arktest.assertTrue(topConstant === 9n);
    arktest.assertEQ(Values.label, "field metadata");
    arktest.assertEQ(Values.count, 11);
    arktest.assertTrue(Values.derived === 9007199254740993n);
    const values = new Values();
    arktest.assertTrue(values.instance === 19n && values.observed === 23n);
    arktest.assertTrue((values.erased as bigint) === 23n);
    arktest.assertEQ(initializerOrder, 12);
}
