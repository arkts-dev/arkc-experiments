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

import { Tuple1, Tuple2, Tuple3 } from "arkruntime";

function main() {

  let t1: [string] = ["test-2"];
  let t2: [string, int] = ["new test-2", 777];
  let t3: [String, Double, Int] = ["3-2", 3.2, 32];
  let t4: [string, int, number, double] = ["a", 1, 2.0, 3.0];

  t1 = t2 as /* @@ label1 */Tuple1;

  t1 = /* @@ label2 */t2 as Tuple1<Int>;

  t2 = /* @@ label3 */t1 as Tuple2<string, Int>;

  t2 = /* @@ label4 */t3 as Tuple2<string, Int>;

  let t = /* @@ label5 */t3 as Tuple;
  t4 = /* @@ label6 */t as Tuple3<String, Int, number>;
}

/* @@? 25:29 Error Semantic error ESE0170: Type 'Tuple1<T0>' is generic but type argument were not provided. */
/* @@? 27:23 Error Semantic error ESE0318: Type 'Tuple1<Int>' cannot be assigned to type '[String]' */
/* @@? 34:23 Error Semantic error ESE0318: Type 'Tuple3<String,Int,Double>' cannot be assigned to type '[String, Int, Double, Double]' */
/* @@? 34:23 Warning Warning W369037: Unchecked cast from 'Tuple' to 'Tuple3<String,Int,Double>'. */
