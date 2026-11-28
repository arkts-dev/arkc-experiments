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

interface Self<T> { compare(value: T): int; }
class Item implements Self<Item> { compare(value: Item): int { return 7; } }
interface Entry<T> { read<U extends Self<U>>(value: T, item: U): U; }
class Reader implements Entry<int> {
    read<V extends Self<V>>(value: int, item: V): V { return item; }
}
abstract class AbstractReader implements Entry<int> {
    abstract read<V extends Self<V>>(value: int, item: V): V;
}
class ConcreteReader extends AbstractReader {
    read<W extends Self<W>>(value: int, item: W): W { return item; }
}
function call(value: Entry<int>, item: Item): Item { return value.read(1, item); }
function main() {
    const item = new Item();
    arktest.assertTrue(call(new Reader(), item) === item);
    arktest.assertTrue(call(new ConcreteReader(), item) === item);
}
