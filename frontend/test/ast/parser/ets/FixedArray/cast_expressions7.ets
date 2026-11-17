/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

class A {}
class B extends A {}

function main(): void {
  let b: FixedArray<B> = [new B()];
  let a: FixedArray<A> = b as FixedArray<A>;
  let b2: FixedArray<B> = a as FixedArray<B>;

  let int_a: FixedArray<int> = [1,2,3];
  let int_a2 = int_a as FixedArray<int>;

  let long_a: FixedArray<long> = /* @@ label */int_a as FixedArray<long>;
}


/* @@? 21:26 Warning Warning W670214: This cast can be excessive because it always succeeds */
/* @@? 25:16 Warning Warning W670214: This cast can be excessive because it always succeeds */
/* @@@ label Warning Warning W0326: Attempting to cast type 'FixedArray<Int>' to 'FixedArray<Long>' can throw 'ClassCastError' exception at runtime */
