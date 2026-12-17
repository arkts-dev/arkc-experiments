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

enum Item: double {
    Red = 1.5,
    Green = 10.3,
    Blue = 7.6,
    First = -214748.3648,
    Second = 123.45,
    Third = 2147483.647,
    One = 1.0,
    one = 1.0,
    oNe = 1.0
}

function main(): void {
    arktest.assertTrue(Item.Red.valueOf() instanceof double)
    arktest.assertEQ(Item.Red.valueOf().toString(), new Double(1.5).toString())
    arktest.assertEQ(Item.Red.toString(), "Red")
    arktest.assertTrue(Item.Green.valueOf() instanceof double)
    arktest.assertEQ(Item.Green.valueOf().toString(), new Double(10.3).toString())
    arktest.assertEQ(Item.Green.toString(), "Green")
    arktest.assertTrue(Item.Blue.valueOf() instanceof double)
    arktest.assertEQ(Item.Blue.valueOf().toString(), new Double(7.6).toString())
    arktest.assertEQ(Item.Blue.toString(), "Blue")
    arktest.assertTrue(Item.First.valueOf() instanceof double)
    arktest.assertEQ(Item.First.valueOf().toString(), new Double(-214748.3648).toString())
    arktest.assertEQ(Item.First.toString(), "First")
    arktest.assertTrue(Item.Second.valueOf() instanceof double)
    arktest.assertEQ(Item.Second.valueOf().toString(), new Double(123.45).toString())
    arktest.assertEQ(Item.Second.toString(), "Second")
    arktest.assertTrue(Item.Third.valueOf() instanceof double)
    arktest.assertEQ(Item.Third.valueOf().toString(), new Double(2147483.647).toString())
    arktest.assertEQ(Item.Third.toString(), "Third")
    arktest.assertTrue(Item.One.valueOf() instanceof double)
    arktest.assertEQ(Item.One.valueOf().toString(), new Double(1.0).toString())
    arktest.assertEQ(Item.One.toString(), "One")
    arktest.assertTrue(Item.one.valueOf() instanceof double)
    arktest.assertEQ(Item.one.valueOf().toString(), new Double(1.0).toString())
    arktest.assertEQ(Item.one.toString(), "one")
    arktest.assertTrue(Item.oNe.valueOf() instanceof double)
    arktest.assertEQ(Item.oNe.valueOf().toString(), new Double(1.0).toString())
    arktest.assertEQ(Item.oNe.toString(), "oNe")
}
