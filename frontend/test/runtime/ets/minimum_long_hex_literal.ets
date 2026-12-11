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

function main(): void {
    const decimal: long = -9223372036854775808;
    const hexadecimal: long = -0x8000_0000_0000_0000;
    const octal: long = -0o1000000000000000000000;
    const binary: long = -0b10000000_00000000_00000000_00000000_00000000_00000000_00000000_00000000;
    arktest.assertEQ(hexadecimal, decimal);
    arktest.assertEQ(octal, decimal);
    arktest.assertEQ(binary, decimal);
    arktest.assertTrue(-0x8000_0000 instanceof Int);
    arktest.assertEQ(hexadecimal, -0x7fff_ffff_ffff_ffff - 1);
}
