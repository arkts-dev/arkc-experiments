/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

function largeIntFallback(value: int | undefined): Int | Long { return value ?? 10000000000; }
function largeShortFallback(value: short | undefined): Short | Int { return value ?? 10000000; }
function largeByteFallback(value: byte | undefined): Byte | Int { return value ?? 10000; }
function doubleIntFallback(value: int | undefined): Int | Double { return value ?? 100.0; }
function floatLongFallback(value: long | undefined): Long | Float { return value ?? 100000.0f; }
function doubleFloatFallback(value: float | undefined): Float | Double { return value ?? 100000.0; }

function main(): void {
    let largeInt = largeIntFallback(undefined);
    arktest.assertTrue(largeInt instanceof Long);
    arktest.assertEQ(largeInt, 10000000000);
    arktest.assertTrue(largeIntFallback(1) instanceof Int);

    let largeShort = largeShortFallback(undefined);
    arktest.assertTrue(largeShort instanceof Int);
    arktest.assertEQ(largeShort, 10000000);
    arktest.assertTrue(largeShortFallback(1 as short) instanceof Short);

    let largeByte = largeByteFallback(undefined);
    arktest.assertTrue(largeByte instanceof Int);
    arktest.assertEQ(largeByte, 10000);
    arktest.assertTrue(largeByteFallback(1 as byte) instanceof Byte);

    arktest.assertTrue(doubleIntFallback(undefined) instanceof Double);
    arktest.assertTrue(doubleIntFallback(1) instanceof Int);
    arktest.assertTrue(floatLongFallback(undefined) instanceof Float);
    arktest.assertTrue(floatLongFallback(1 as long) instanceof Long);
    arktest.assertTrue(doubleFloatFallback(undefined) instanceof Double);
    arktest.assertTrue(doubleFloatFallback(1.0f) instanceof Float);
}
