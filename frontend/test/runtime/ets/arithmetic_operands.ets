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

module arithmetic_operands;

function narrow(x: int): void {
    arktest.assertEQ(x + 127, 147);
    arktest.assertEQ(x + 128, 148);
    arktest.assertEQ(x - 127, -107);
    arktest.assertEQ(x - 128, -108);
    arktest.assertEQ(x + (-128), -108);
    arktest.assertEQ(x - (-129), 149);
}

function ordered(x: int, y: int): void {
    arktest.assertEQ(x / y, 6);
    arktest.assertEQ(x % y, 2);
    arktest.assertEQ(x << y, 160);
    arktest.assertEQ(x >> y, 2);
    arktest.assertEQ((-x) >>> y, 536870909);
    arktest.assertEQ(x - (x = y), 17);
    arktest.assertEQ(x + (x = 5), 8);
    arktest.assertEQ(x * (x = 7), 35);
}

function wide(x: long, y: long, a: double, b: double): void {
    arktest.assertEQ(x + y, 4294967299);
    arktest.assertEQ(x * y, 12884901888);
    arktest.assertEQ(x - y, 4294967293);
    arktest.assertEQ(a / b, 2.5);
    arktest.assertEQ(a - b, 3.0);
}

function main(): void {
    narrow(20);
    ordered(20, 3);
    wide(4294967296, 3, 5.0, 2.0);
}
