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

function multiply(left: long, right: int): long {
    return left as long * right as long;
}

function assertLeft(x: int, y: int, z: int): int {
    return (x + y as int) * z;
}

function assertMiddle(x: int, y: int, z: int): int {
    return x + (y as int) * z;
}

function main(): void {
    let factor: long = 4;
    let expected: long = 20;
    arktest.assertEQ(multiply(factor, 5), expected);
    arktest.assertEQ(assertLeft(2, 3, 4), 20);
    arktest.assertEQ(assertMiddle(2, 3, 4), 14);
}
