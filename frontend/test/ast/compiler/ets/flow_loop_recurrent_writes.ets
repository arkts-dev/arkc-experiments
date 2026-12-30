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
function repeatedDo(again: boolean, value: Item | undefined): int {
    if (value == undefined) { return 0; }
    do {
        const result = value.read();
        value = undefined;
    } while (again);
    return 0;
}
function continuedFinally(again: boolean, value: Item | undefined): int {
    if (value == undefined) { return 0; }
    while (again) {
        const result = value.read();
        try { break; } finally { value = undefined; continue; }
    }
    return 0;
}
function testStore(value: Item | undefined): int {
    if (value == undefined) { return 0; }
    while ((value = undefined) == undefined) {
        return value.read();
    }
    return 0;
}
function recurrentPattern(again: boolean, value: Item | undefined): int {
    if (value == undefined) { return 0; }
    while (again) {
        const result = value.read();
        [value] = [undefined];
    }
    return 0;
}

function invoke(action: () => void): void { action(); }
function callbackReplacement(again: boolean, value: Item | undefined): int {
    if (value == undefined) { return 0; }
    while (again) {
        const result = value.read();
        invoke() { value = undefined; return; }
    }
    return 0;
}

/* @@? 20:24 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@? 28:24 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@? 36:16 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@? 43:24 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@? 53:24 Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
