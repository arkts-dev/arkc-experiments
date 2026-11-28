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

namespace Origin {
    export interface Self<T, U> {
        value(): T;
        compare(other: U): int;
    }
    export class Item implements Self<string, Item> {
        value(): string { return "item"; }
        compare(other: Item): int { return 7; }
    }
    export class Parent<T> {
        read<U extends Self<T, U>, V extends U = U>(value: int, item: V): V { return item; }
    }
}
interface Entry<T, R> {
    read<X extends Origin.Self<R, X>, Y extends X = X>(value: T, item: Y): Y;
}
class Reader extends Origin.Parent<string> implements Entry<int, string> {}
function call(value: Entry<int, string>, item: Origin.Item): Origin.Item {
    return value.read<Origin.Item>(1, item);
}
function main() {
    const item = new Origin.Item();
    arktest.assertTrue(call(new Reader(), item) === item);
}
