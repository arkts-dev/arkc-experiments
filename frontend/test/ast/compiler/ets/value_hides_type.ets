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

class Item {}

function shadow(Item: Item): Item {
    let value: Item = Item;
    let values: Item[] = [];
    let create = () => new Item();
    return Item;
}

function shadowGeneric<T>(T: T): T {
    let value: T = T;
    return T;
}

function beforeDeclaration(): void {
    let x = new Item();
    let Item: int = 0;
}

namespace Inner {
    export const Item: int = 1;
    export function test(x: Item): void {}
}

function self(Item: Item = new Item()): Item {
    return Item;
}

/* @@? 19:16 Error Semantic error ESE936923: 'Item' names a value and cannot be used as a type. */
/* @@? 20:17 Error Semantic error ESE936923: 'Item' names a value and cannot be used as a type. */
/* @@? 21:28 Error Semantic error ESE936923: 'Item' names a value and cannot be used as a type. */
/* @@? 26:16 Error Semantic error ESE936923: 'T' names a value and cannot be used as a type. */
/* @@? 31:17 Error Semantic error ESE936923: 'Item' names a value and cannot be used as a type. */
/* @@? 37:29 Error Semantic error ESE936923: 'Item' names a value and cannot be used as a type. */
/* @@? 40:32 Error Semantic error ESE936923: 'Item' names a value and cannot be used as a type. */
