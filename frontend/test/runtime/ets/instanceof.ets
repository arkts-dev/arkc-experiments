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

function bar() {}

function foo(): () => void {
    return bar;
}

function main(): void {
  let obj = new Boolean();
  let nobj: Object|null = null;

  arktest.assertTrue(null instanceof null)
  arktest.assertTrue(nobj instanceof null)
  arktest.assertTrue(!(obj instanceof null))

  let arr: FixedArray<int | undefined> = [1, 2, 3];

  arktest.assertTrue(arr instanceof Object)
  arktest.assertTrue(!(arr instanceof Long))
  arktest.assertTrue(obj instanceof Object)
  arktest.assertTrue(obj instanceof Boolean)
  arktest.assertTrue(!(obj instanceof Long))

  let intArr: FixedArray<int | undefined> = [1, 2, 3];

  arktest.assertTrue(intArr instanceof FixedArray<int | undefined>)
  arktest.assertTrue(intArr instanceof Object)
  arktest.assertTrue(!(intArr instanceof Long))
  arktest.assertTrue((intArr instanceof FixedArray<Int | undefined>))
  arktest.assertTrue(!(intArr instanceof Int))

  let integerArr: FixedArray<Int | undefined> = new FixedArray<Int | undefined>(10);

  arktest.assertTrue(integerArr instanceof FixedArray<Int | undefined>)
  arktest.assertTrue(integerArr instanceof Object)
  arktest.assertTrue(!(intArr instanceof FixedArray<Number | undefined>))
  arktest.assertTrue((integerArr instanceof FixedArray<int | undefined>))
  arktest.assertTrue(!(integerArr instanceof Int))

  let integerArrArr: FixedArray<FixedArray<int | undefined> | undefined> = [[10], [20]];

  arktest.assertTrue(integerArrArr instanceof FixedArray<FixedArray<int | undefined> | undefined>)
  arktest.assertTrue(integerArrArr instanceof Object)
  arktest.assertTrue(!(integerArrArr instanceof FixedArray<Int | undefined>))
  arktest.assertTrue(!(integerArrArr instanceof Int))
  arktest.assertTrue(!(integerArrArr instanceof FixedArray<FixedArray<Long | undefined> | undefined>))

  let f: () => void = foo();

  arktest.assertTrue(f instanceof Function)

  arktest.assertTrue(bar instanceof Function)

  return;
}
