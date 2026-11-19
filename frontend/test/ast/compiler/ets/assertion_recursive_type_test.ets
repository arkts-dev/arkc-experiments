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

class AssertionReadonlyElement { value: int = 1; }
type RecursiveValueTest = FixedArray<RecursiveValueTest> | ValueArray<int>;
type RecursiveReadonlyTest = FixedArray<RecursiveReadonlyTest> | Readonly<AssertionReadonlyElement>;
function testValue(value: Object): boolean { return value instanceof /* @@ value */RecursiveValueTest; }
function testReadonly(value: Object): boolean { return value instanceof /* @@ readonly */RecursiveReadonlyTest; }
/* @@@ value Error Semantic error ESE18871: Cannot check for an instance of erased type 'FixedArray<RecursiveValueTest>|ValueArray<Int>'. */
/* @@@ readonly Error Semantic error ESE18871: Cannot check for an instance of erased type 'FixedArray<RecursiveReadonlyTest>|Readonly<AssertionReadonlyElement>'. */
