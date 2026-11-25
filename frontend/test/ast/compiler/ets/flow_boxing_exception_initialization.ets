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

class Item { read(): int { return 7; } }
function declaration(value: int, item: Item): int {
    let result: Item;
    try {
        let boxed: Object = value;
        result = item;
    } catch (error) {}
    return result.read();
}
function assignment(value: int, item: Item): int {
    let result: Item;
    let boxed: Object;
    try {
        boxed = value;
        result = item;
    } catch (error) {}
    return result.read();
}
function returned(value: int): Object {
    let result: Item;
    try { return value; }
    catch (error) { return result.read(); }
}
function main() {}

/* @@? 23:12 Error Semantic error ESE0375: Variable 'result' is used before being assigned. */
/* @@? 32:12 Error Semantic error ESE0375: Variable 'result' is used before being assigned. */
/* @@? 37:28 Error Semantic error ESE0375: Variable 'result' is used before being assigned. */
