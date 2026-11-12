/**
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

function checkCatch(): void {
    let value: string | null = 'before';
    let sink: string | null = null;
    let caughtNull = false;
    try {
        sink = (value = null);
        throw new Error('after assignment');
    } catch (error) {
        // Narrow again after the nested write instead of using the pre-try type.
        if (value != null) {
            arktest.assertEQ(value.length, 6);
        } else {
            caughtNull = true;
        }
    }
    arktest.assertTrue(caughtNull);
}

function checkLoop(): void {
    let value: string | null = 'before';
    let sink: string | null = null;
    let count = 0;
    let strings = 0;
    let nulls = 0;
    while (count < 2) {
        // A fresh guard must still permit access on the non-null path.
        if (value != null) {
            arktest.assertEQ(value.length, 6);
            strings += 1;
        } else {
            nulls += 1;
        }
        sink = (value = null);
        count += 1;
    }
    arktest.assertEQ(strings, 1);
    arktest.assertEQ(nulls, 1);
}

function checkGuardedRootRead(): void {
    let value: string | null = 'before';
    let sink: string | null = null;
    let count = 0;
    while (value != null && count < 2) {
        // Root identifier reads must preserve the existing condition narrowing.
        arktest.assertEQ(value.length, 6);
        value = value;
        sink = value;
        count += 1;
    }
    arktest.assertEQ(count, 2);
    arktest.assertEQ(sink, 'before');
}

function main(): void {
    checkCatch();
    checkLoop();
    checkGuardedRootRead();
}
