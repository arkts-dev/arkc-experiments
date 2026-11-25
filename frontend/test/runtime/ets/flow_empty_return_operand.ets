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

class Trace { count: int = 0; }
function absentNumber(): number {
    let value: number | undefined;
    return value!;
}
function absentInt(trace: Trace): int {
    let value: int | undefined;
    try { return value!; } finally { trace.count++; }
}
function ordinary(value: number | undefined): number { return value!; }
function main() {
    try {
        absentNumber();
        arktest.assertTrue(false);
    } catch (error) {
        arktest.assertTrue(error instanceof NullPointerError);
    }
    const trace = new Trace();
    try {
        absentInt(trace);
        arktest.assertTrue(false);
    } catch (error) {
        arktest.assertTrue(error instanceof NullPointerError);
    }
    arktest.assertEQ(trace.count, 1);
    arktest.assertEQ(ordinary(2.5), 2.5);
}
