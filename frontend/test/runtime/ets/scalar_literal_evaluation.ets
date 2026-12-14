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

let effects: int = 0;
function choose(): boolean {
    effects++;
    return effects == 1;
}
function stringPart(): string {
    effects++;
    return "a";
}
class Defaults {
    flag: boolean;
    value: int;
}
function main(): void {
    arktest.assertEQ("prefix" + (choose() ? 2 : 3), "prefix2");
    arktest.assertEQ(effects, 1);
    arktest.assertEQ("prefix" + (choose() ? true : false), "prefixfalse");
    arktest.assertEQ(effects, 2);
    arktest.assertEQ("prefix" + (choose() ? c'a' : c'b'), "prefixb");
    arktest.assertEQ(effects, 3);
    let literal: string = stringPart() + "b";
    arktest.assertEQ(literal, "ab");
    arktest.assertEQ(effects, 4);
    let big: bigint = 123456789012345678901234567890n;
    arktest.assertEQ(big + 1n, 123456789012345678901234567891n);
    let narrow: int = 1 as int;
    let tuple: [int, string] = [narrow, "element"];
    arktest.assertEQ(tuple[0], 1);
    arktest.assertEQ(tuple[1], "element");
    let defaults = new Defaults();
    arktest.assertFalse(defaults.flag);
    arktest.assertEQ(defaults.value, 0);
}
