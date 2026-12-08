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

class Item {
    constructor(fail: boolean) { if (fail) { throw new Error("constructor"); } }
    read(): int { return 7; }
}
function read(fail: boolean): int {
    const failure = new Error("after constructor");
    let result: Item;
    try { result = new Item(fail); throw failure; }
    catch (error) { return result.read(); }
}
function main() {}

class Pack { constructor(...items: FixedArray<int>) {} }

function pack(item: Item): int {
    let saved: Item;
    try { new Pack((saved = item).read()); }
    catch (error) { return /* @@ rest */saved.read(); }
    return 0;
}

/* @@? 24:28 Error Semantic error ESE0375: Variable 'result' is used before being assigned. */
/* @@@ rest Error Semantic error ESE0375: Variable 'saved' is used before being assigned. */

function failAfterBox(first: Object, second: Item): never { throw new Error(); }

function callBoxingBeforeStore(number: int, item: Item): Item {
    let saved: Item;
    try { failAfterBox(number, saved = item); }
    catch (error) { return /* @@ argument_conversion */saved; }
}

function failAfterPacking(...items: FixedArray<Item>): never { throw new Error(); }

function callPackingBeforeStore(item: Item): Item {
    let saved: Item;
    try { failAfterPacking(saved = item); }
    catch (error) { return /* @@ rest_allocation */saved; }
}

class Reader {
    get read(): (item: Item) => int { throw new Error("getter"); }
}

function callGetterBeforeStore(receiver: Reader, item: Item): int {
    let saved: Item;
    try { return receiver.read(saved = item); }
    catch (error) { return /* @@ callee */saved.read(); }
}

/* @@@ argument_conversion Error Semantic error ESE0375: Variable 'saved' is used before being assigned. */
/* @@@ rest_allocation Error Semantic error ESE0375: Variable 'saved' is used before being assigned. */
/* @@@ callee Error Semantic error ESE0375: Variable 'saved' is used before being assigned. */
