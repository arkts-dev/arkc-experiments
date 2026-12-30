/**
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
 	 
class A {} 
class B extends A {}
class C {}
function foo<T extends B>(x: T): boolean {
    return x instanceof A
}
function bar<T extends B>(x: T): boolean {
    return x instanceof C
}

class Array<T> {}
let b: Array<int> = new Array<int>()
arktest.assertTrue(b instanceof Array)



/* @@? 26:16 Error Semantic error ESE0349: Class 'Array' is already declared. */
