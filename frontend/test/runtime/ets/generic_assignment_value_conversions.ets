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

enum E { One = 1 }
enum Word { One = "a" }
function enumeration<T extends E>(value: T): Any {
    let storage: int = 0;
    const result = (storage = value);
    arktest.assertEQ(storage, 1);
    return result;
}
function numeric<T extends int>(value: T): Any {
    let storage: long = 0;
    const result = (storage = value);
    arktest.assertEQ(storage, 1);
    return result;
}
function optional<T extends int>(value: T): Any {
    let storage: long | undefined;
    const result = (storage = value);
    arktest.assertEQ(storage, 1);
    return result;
}
function text<T extends Word>(value: T): Any {
    let storage: string = "";
    const result = (storage = value);
    arktest.assertEQ(storage, "a");
    return result;
}
function unchanged<T>(value: T): T {
    let storage: T = value;
    return (storage = value);
}
function unchangedNumeric<T extends int>(value: T): T {
    let storage: int = value;
    return (storage = value);
}
function main(): void {
    arktest.assertTrue(enumeration<E>(E.One) instanceof Int);
    arktest.assertFalse(enumeration<E>(E.One) instanceof E);
    arktest.assertTrue(numeric<int>(1) instanceof Long);
    arktest.assertFalse(numeric<int>(1) instanceof Int);
    arktest.assertTrue(optional<int>(1) instanceof Long);
    arktest.assertTrue(text<Word>(Word.One) instanceof String);
    arktest.assertFalse(text<Word>(Word.One) instanceof Word);
    arktest.assertTrue(unchanged<E>(E.One) instanceof E);
    arktest.assertTrue(unchanged<int>(1) instanceof Int);
    arktest.assertTrue(unchangedNumeric<int>(1) instanceof Int);
}
