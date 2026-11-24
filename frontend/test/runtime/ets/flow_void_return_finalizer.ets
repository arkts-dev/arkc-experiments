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

let count: int = 0;
function touch(): void { count += 1; }
function finish(): void {
    try { return touch(); } finally { count += 10; }
}
function boxed(): Any {
    try { return touch(); } finally { count += 10; }
}
function through<T extends void>(value: T): T {
    try { return value; } finally { count += 10; }
}
function nested(): void {
    try {
        try { return touch(); } finally { count += 10; }
    } finally { count += 100; }
}
function overridden() {
    try { return touch(); } finally { count += 10; return 5; }
}
function main() {
    finish();
    arktest.assertEQ(count, 11);
    count = 0;
    arktest.assertTrue(boxed() === undefined);
    arktest.assertEQ(count, 11);
    count = 0;
    arktest.assertTrue(through<void>(undefined) === undefined);
    arktest.assertEQ(count, 10);
    count = 0;
    nested();
    arktest.assertEQ(count, 111);
    count = 0;
    const result: int = overridden();
    arktest.assertEQ(result, 5);
    arktest.assertEQ(count, 11);
}
