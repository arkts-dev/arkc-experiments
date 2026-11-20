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

enum BoundNumericEnum { ZERO, ONE }
enum BoundTextualEnum { VALUE = "value" }
function numericBound<T extends Int>(value: T): Long { return value; }
function enumBound<T extends BoundNumericEnum>(value: T): int { return value; }
function enumUnion<T extends BoundNumericEnum>(value: T | BoundNumericEnum): long { return value; }
function stringEnumUnion<T extends BoundTextualEnum>(value: T | BoundTextualEnum): string { return value; }
function conditionalEnum<T extends BoundNumericEnum>(value: T | BoundNumericEnum, choose: boolean): long {
    return choose ? value : BoundNumericEnum.ONE;
}
function conditionalValue<T extends BoundNumericEnum>(value: T | BoundNumericEnum, choose: boolean): long {
    return choose ? value : 7;
}
function conditionalNumber<T extends BoundNumericEnum>(value: T, choose: boolean): number {
    return choose ? value : 0.5;
}
function directConditionalNumber(choose: boolean): number { return choose ? enumEffect() : 0.25; }
let enumEffects: int = 0;
function enumEffect(): BoundNumericEnum { enumEffects++; return BoundNumericEnum.ONE; }
function numericChain<T extends Int, U extends T>(value: U): Long { return value; }
function enumChain<T extends BoundNumericEnum, U extends T>(value: U): long { return value; }
function main(): void {
    arktest.assertEQ(numericChain<Int, Int>(7), Int.toLong(7));
    arktest.assertEQ(enumChain<BoundNumericEnum, BoundNumericEnum>(BoundNumericEnum.ONE), Int.toLong(1));
    let effectValue: long = enumEffect();
    arktest.assertEQ(effectValue, Int.toLong(1));
    arktest.assertEQ(enumEffects, 1);
    arktest.assertEQ(conditionalNumber<BoundNumericEnum>(BoundNumericEnum.ONE, true), 1.0);
    arktest.assertEQ(conditionalNumber<BoundNumericEnum>(BoundNumericEnum.ONE, false), 0.5);
    arktest.assertEQ(directConditionalNumber(true), 1.0);
    arktest.assertEQ(directConditionalNumber(false), 0.25);
    arktest.assertEQ(enumEffects, 2);
    arktest.assertEQ(numericBound<Int>(7), Int.toLong(7));
    arktest.assertEQ(enumBound<BoundNumericEnum>(BoundNumericEnum.ONE), 1);
    arktest.assertEQ(enumUnion<BoundNumericEnum>(BoundNumericEnum.ONE), Int.toLong(1));
    arktest.assertEQ(stringEnumUnion<BoundTextualEnum>(BoundTextualEnum.VALUE), "value");
    arktest.assertEQ(conditionalEnum<BoundNumericEnum>(BoundNumericEnum.ZERO, true), Int.toLong(0));
    arktest.assertEQ(conditionalEnum<BoundNumericEnum>(BoundNumericEnum.ZERO, false), Int.toLong(1));
    arktest.assertEQ(conditionalValue<BoundNumericEnum>(BoundNumericEnum.ZERO, true), Int.toLong(0));
    arktest.assertEQ(conditionalValue<BoundNumericEnum>(BoundNumericEnum.ZERO, false), Int.toLong(7));
}
