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

class Item { read(): int { return 1; } }
function read(skip: boolean): int {
    let result: Item;
    done: do {
        if (skip) { continue done; }
        result = new Item();
    } while (false);
    return result.read();
}
function update(skip: boolean): void {
    let result: Item;
    done: for (let i = 0; i < 1; result.read(), i++) {
        if (skip) { continue done; }
        result = new Item();
    }
}
class Holder {
    item: Item;
    constructor(skip: boolean) {
        done: do {
            if (skip) { continue done; }
            this.item = new Item();
        } while (false);
    }
}
function main() {}

/* @@? 23:12 Error Semantic error ESE0375: Variable 'result' is used before being assigned. */
/* @@? 27:34 Error Semantic error ESE0375: Variable 'result' is used before being assigned. */
/* @@? 33:5 Error Semantic error ESE0280: Property 'item' might not have been initialized. */
