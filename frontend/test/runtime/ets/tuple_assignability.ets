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

import { Tuple0, Tuple1, Tuple2, Tuple3, Tuple15 } from "arkruntime";

function foo(): string {
   return "+4 at last!"
}

function main() {

  let t0 = new Tuple0();

  let t11 = new Tuple1<String>("test-1");
  let t12: [string] = ["test-2"];

  let t21 = new Tuple2<String, Int>("new test-1", 7);
  let t22: [string, int] = ["new test-2", 777];

  let t31 = new Tuple3<String, Int, Double>("3", 2, 1.1);
  let t32: [String, Int, Double] = ["3-2", 32, 3.2];

  let literal: [String, Int, number, Double, String, Int, String, Double, String, Int, String, Double, String, Int, String] =
    ["one", 2, 3.3, 4.0, "five", 6, "7", 8.0, "nine", 10, "11", 12.0, "thirteen", 14, "15"];
  let instance = new Tuple15<String, Int, number, Double, String, Int, String, Double, String, Int, String, Double, String, Int, String>(
    "one", 2, 3.3, 4.0, "five", 6, "7", 8.0, "nine", 10, "11", 12.0, "thirteen", 14, "15");

  literal[0] = "one" + "-" + "one";
  literal[19 - 5] = foo();
  arktest.assertEQ(literal.unsafeGet(0), "one-one");
  arktest.assertEQ(literal[7 + 7], foo());
  arktest.assertEQ(literal.unsafeGet(2 * 7), foo());

  let t: Tuple = t0;
  t = t12;
  t = t22;
  t = t31;
  t = instance;
  arktest.assertEQ(t.unsafeGet(1), 2);
  arktest.assertEQ(t.unsafeGet(14), "15");

  t12 = t11;
  t22 = t21;
  t32 = t31;
  arktest.assertEQ(t12[0], "test-1");
  arktest.assertEQ(t22[1], 7);
  arktest.assertEQ(t32[2], 1.1);

  instance = literal;
  literal = instance;
  arktest.assertEQ(literal.unsafeGet(14), foo());
  arktest.assertEQ(literal.unsafeGet(4), "five");
}
