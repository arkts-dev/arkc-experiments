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

enum Order { First = 80, Second = -10, Third = -10 }
enum Label { A = "not the name" }

function main(): void {
    const first: Enum = Order.First;
    arktest.assertEQ(first.name, "First");
    arktest.assertEQ(first.ordinal, 0);
    arktest.assertTrue(first.compareTo(Order.Second) < 0);
    arktest.assertTrue(Order.Third.compareTo(Order.Second) > 0);
    arktest.assertEQ(Order.Second.compareTo(Order.Second), 0);
    arktest.assertEQ(Label.A.toString(), "A");
    arktest.assertEQ(Label.A.valueOf(), "not the name");
    arktest.assertEQ(JSON.stringify(Label.A), '"not the name"');
    arktest.assertEQ(JSON.stringify(Order.Second), "-10");
    const items = Order.values();
    items[0] = Order.Third;
    arktest.assertTrue(Order.values()[0] === first);
    arktest.assertTrue(Order.valueOf("First") === first);
    arktest.assertTrue(Order.fromValue(80) === first);
    arktest.expectThrow(() => { Label.valueOf("not the name"); }, e => e instanceof IllegalArgumentError);
}
