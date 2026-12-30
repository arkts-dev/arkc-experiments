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

class Base {}
class Derived extends Base {}
class Parent {
    f(value: Derived): Base { return new Base(); }
}
class Child extends Parent {
    override f(value: Base): Derived { return new Derived(); }
}
function dispatch(parent: Parent, value: Derived): Base { return parent.f(value); }
arktest.assertTrue(dispatch(new Child(), new Derived()) instanceof Derived);

/* @@? 22:15 Error Semantic error ESE0136: Method 'f(value: Base): Derived' in 'Child' does not override any method. */
