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

class Node { value: int = 1; }
class Leaf extends Node { extra: int = 2; }
class Parent<T extends Node> {
    f(x: T, pair: [T]): [T] { return pair; }
}
class Child extends Parent<Leaf> {
    override f(x: Leaf, pair: [Leaf]): [Leaf] { pair[0] = x; return pair; }
}
function dispatch(p: Parent<Leaf>, x: Leaf, pair: [Leaf]): [Leaf] { return p.f(x, pair); }
const leaf = new Leaf();
const pair: [Leaf] = [leaf];
const result = dispatch(new Child(), leaf, pair);
arktest.assertEQ(result, pair);
arktest.assertEQ(result[0].extra, 2);
