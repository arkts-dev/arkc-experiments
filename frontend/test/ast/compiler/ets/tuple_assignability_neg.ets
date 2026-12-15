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

function main() {

  let t0: [] = [];

  let t1: [string] = ["test"];

  let t2: [string, int] = ["new test", 2];

  let t3: [String, Double, Int] = ["3", 3.3, 3];

  let t4: [string, int, number, double] = ["a", 1, 2.0, 3.0];
  let t5: [string, int, number, double, string] = ["a", 1, 2.0, 3.0, "b"];

  t3 = t0;
  t2 = t0;
  t1 = t0;

  t2 = t1
  t3 = t1;
  t4 = t1;

  t2 = t3;
  t3 = t2;
  t5 = t2;

  t3 = t4;
  t5 = t3;

  t4 = t2;
  t5 = t4;
  t5 = t1;
}

/* @@? 29:8 Error Semantic error ESE0318: Type '[]' cannot be assigned to type '[String, Double, Int]' */
/* @@? 30:8 Error Semantic error ESE0318: Type '[]' cannot be assigned to type '[String, Int]' */
/* @@? 31:8 Error Semantic error ESE0318: Type '[]' cannot be assigned to type '[String]' */
/* @@? 33:8 Error Semantic error ESE0318: Type '[String]' cannot be assigned to type '[String, Int]' */
/* @@? 34:8 Error Semantic error ESE0318: Type '[String]' cannot be assigned to type '[String, Double, Int]' */
/* @@? 35:8 Error Semantic error ESE0318: Type '[String]' cannot be assigned to type '[String, Int, Double, Double]' */
/* @@? 37:8 Error Semantic error ESE0318: Type '[String, Double, Int]' cannot be assigned to type '[String, Int]' */
/* @@? 38:8 Error Semantic error ESE0318: Type '[String, Int]' cannot be assigned to type '[String, Double, Int]' */
/* @@? 39:8 Error Semantic error ESE0318: Type '[String, Int]' cannot be assigned to type '[String, Int, Double, Double, String]' */
/* @@? 41:8 Error Semantic error ESE0318: Type '[String, Int, Double, Double]' cannot be assigned to type '[String, Double, Int]' */
/* @@? 42:8 Error Semantic error ESE0318: Type '[String, Double, Int]' cannot be assigned to type '[String, Int, Double, Double, String]' */
/* @@? 44:8 Error Semantic error ESE0318: Type '[String, Int]' cannot be assigned to type '[String, Int, Double, Double]' */
/* @@? 45:8 Error Semantic error ESE0318: Type '[String, Int, Double, Double]' cannot be assigned to type '[String, Int, Double, Double, String]' */
/* @@? 46:8 Error Semantic error ESE0318: Type '[String]' cannot be assigned to type '[String, Int, Double, Double, String]' */
