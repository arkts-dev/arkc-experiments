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

import { Tuple1, Tuple2, Tuple3, Tuple15 } from "arkruntime";

function main() {

  let t0: []  = [];

  let t11 = new Tuple1<String>("test-1");
  let t12: [string] = ["test-2"];

  let t21 = new Tuple2<String, Int>("new test-1", 7);
  let t22: [string, int] = ["new test-2", 777];

  let t31: Tuple3<String, Int, Double> = new Tuple3<String, Int, Double>("3", 2, 1.1);
  let t32: [String, Int, Double] = ["3-2", 32, 3.2] as [String, Int, Double];

  let literal: [String, Int, number, Double, String, Int, String, Double, String, Int, String, Double, String, Int, String] =
    ["one", 2, 3.3, 4.0, "five", 6, "7", 8.0, "nine", 10, "11", 12.0, "thirteen", 14, "15"];
  let instance = new Tuple15<String, Int, number, Double, String, Int, String, Double, String, Int, String, Double, String, Int, String>(
    "one", 2, 3.3, 4.0, "five", 6, "7", 8.0, "nine", 10, "11", 12.0, "thirteen", 14, "15");

  let t: Tuple = t0;
  arktest.assertEQ(" : length = 0", t + " : length = " + t.length);

  t = t11 as Tuple;
  arktest.assertEQ("test-1 : length = 1", t + " : length = " + t.length);

  t = t12 as Tuple;
  arktest.assertEQ("test-2 : length = 1", t + " : length = " + t.length);

  arktest.assertEQ("new test-1,7 : length = 2", (t21 as Tuple) + " : length = " + (t21 as Tuple).length);

  t = t22 as Tuple;
  arktest.assertEQ("new test-2,777 : length = 2", t + " : length = " + t.length);

  t = t31 as Tuple;
  arktest.assertEQ("3,2,1.1 : length = 3", t + " : length = " + t.length);

  arktest.assertEQ("3-2,32,3.2 : length = 3", (t32 as Tuple) + " : length = " + (t32 as Tuple).length);

  const expected = "one,2,3.3,4,five,6,7,8,nine,10,11,12,thirteen,14,15 : length = 15";
  t = literal as Tuple;
  arktest.assertEQ(expected, t + " : length = " + t.length);
  t = instance as Tuple;
  arktest.assertEQ(expected, t + " : length = " + t.length);
}
