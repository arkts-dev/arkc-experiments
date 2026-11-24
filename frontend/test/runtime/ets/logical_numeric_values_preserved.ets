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

let calls = 0;
function getLong(): long { calls = calls + 1; return 9; }
function logicalInt(value: int): Object { return value || 3.5; }
function logicalLong(value: long): Object { return value || 3.5; }
function coalesceInt(value: int | undefined): Object { return value ?? 3.5; }
function shortDefault(value: short | undefined): Object { return value ?? 0; }
function shortLargeDefault(value: short | undefined): Object { return value ?? 40000; }
function floatFallback(value: float): Object { return value || 16777217; }
function main(): void {
    arktest.assertEQ(logicalInt(0) instanceof Double, true);
    arktest.assertEQ(logicalInt(2) instanceof Int, true);
    arktest.assertEQ(logicalLong(0 as long) instanceof Double, true);
    arktest.assertEQ(coalesceInt(undefined) instanceof Double, true);
    arktest.assertEQ(coalesceInt(0) instanceof Int, true);
    arktest.assertEQ(shortDefault(undefined) instanceof Short, true);
    arktest.assertEQ(shortDefault(2 as short) instanceof Short, true);
    arktest.assertEQ(shortLargeDefault(undefined) instanceof Int, true);
    arktest.assertEQ(shortLargeDefault(2 as short) instanceof Short, true);
    let exact = floatFallback(0.0f);
    arktest.assertTrue(exact instanceof Int);
    arktest.assertEQ(exact as Int, 16777217);
    arktest.assertTrue(floatFallback(1.0f) instanceof Float);
    let result: Any = 0.5 && getLong();
    arktest.assertEQ(calls, 1);
    arktest.assertEQ(result instanceof Long, true);
}
