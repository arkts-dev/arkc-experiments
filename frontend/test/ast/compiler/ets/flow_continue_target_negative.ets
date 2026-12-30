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
function update(value: Item | undefined, skip: boolean): void {
    outer: for (let i = 0; i < 1; value.read(), i++) {
        do {
            if (skip) { skip = false; continue outer; }
            value = new Item();
        } while (false);
    }
}
function finalizer(value: Item | undefined, replace: boolean): int {
    done: while (true) {
        try { break done; } finally { if (replace) { value = new Item(); } }
    }
    return value.read();
}
function overwritten(value: Item | undefined): int {
    done: while (true) {
        value = new Item();
        try { break done; } finally { value = undefined; }
    }
    return value.read();
}
function main(): void {}

/* @@? 18:35 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@? 29:12 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@? 36:12 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
