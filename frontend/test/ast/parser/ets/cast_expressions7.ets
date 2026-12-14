/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
  let b: B[] = [new B()];
  let a: A[] = /* @@ label1 */b as A[];
  let b2: B[] = /* @@ label2 */a as B[];

  let int_a: int[] = [1,2,3];
  let int_a2 = /* @@ label3 */int_a as int[];

  let long_a: long[] = /* @@ label4 */int_a as long[];
}

/* @@? 21:31 Warning Warning W369037: Unchecked cast from 'Array<B>' to 'Array<A>'. */
/* @@? 22:32 Warning Warning W369037: Unchecked cast from 'Array<A>' to 'Array<B>'. */
/* @@? 27:39 Warning Warning W369037: Unchecked cast from 'Array<Int>' to 'Array<Long>'. */
/* @@@ label3 Warning Warning W816719: This cast has no effect. */
