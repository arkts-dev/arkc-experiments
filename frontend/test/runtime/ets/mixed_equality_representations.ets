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

enum EqualityEnum { A, B }
let equalityEffects: int = 0;
function equalityBoolean(): boolean { equalityEffects = equalityEffects * 10 + 1; return true; }
function equalityByte(): byte { equalityEffects = equalityEffects * 10 + 2; return 1; }
function equalityVoid(): void { equalityEffects++; }
function compareBooleanByte(left: boolean, right: byte): boolean { return left == right; }
function compareCharBoolean(left: char, right: boolean): boolean { return left === right; }
function compareEnumBoolean(left: EqualityEnum, right: boolean): boolean { return left != right; }
function main(): void {
    arktest.assertFalse(compareBooleanByte(true, 1));
    arktest.assertFalse(compareBooleanByte(false, 0));
    arktest.assertFalse(compareCharBoolean(c'a', true));
    arktest.assertTrue(compareEnumBoolean(EqualityEnum.A, false));
    arktest.assertTrue(compareEnumBoolean(EqualityEnum.B, true));
    equalityEffects = 0;
    arktest.assertFalse(equalityBoolean() == equalityByte());
    arktest.assertEQ(equalityEffects, 12);
    equalityEffects = 0;
    arktest.assertTrue(equalityByte() !== equalityBoolean());
    arktest.assertEQ(equalityEffects, 21);
    equalityEffects = 0;
    arktest.assertTrue(equalityVoid() === undefined);
    arktest.assertEQ(equalityEffects, 1);
    arktest.assertFalse(equalityVoid() == 0);
    arktest.assertEQ(equalityEffects, 2);
    arktest.assertTrue((1 as byte) == (1 as long));
    arktest.assertTrue(new Boolean(true) == true);
}
