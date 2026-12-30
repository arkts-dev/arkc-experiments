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

class Item { value: int = 1; }

function ownReplacement(): void {
    let value: Item | undefined = new Item();
    const replace = (): void => {
        if (value !== undefined) {
            value = undefined;
            /* @@ own */value.value;
        }
    };
    replace();
}

function siblingReplacement(): () => int {
    let value: Item | undefined = new Item();
    const replace = (): void => { value = undefined; };
    return (): int => {
        if (value !== undefined) {
            replace();
            return /* @@ sibling */value.value;
        }
        return 0;
    };
}

function savedPredicate(): () => int {
    let value: Item | undefined = new Item();
    const present = value !== undefined;
    return (): int => {
        value = undefined;
        if (present) { return /* @@ saved */value.value; }
        return 0;
    };
}

function replacementOfSameType(): () => int {
    let value: Item | undefined = new Item();
    return (): int => {
        if (value === undefined) { return 0; }
        const previous = /* @@ same_type */value.value;
        value = new Item();
        return previous;
    };
}

function previousIteration(value: Item | undefined): int {
    let saved = false;
    for (let i = 0; i < 2; ++i) {
        const copy = value;
        if (i == 0) { saved = copy !== undefined; }
        const present = saved;
        const read = (): int => present ? /* @@ stale */copy.value : 0;
        value = undefined;
        if (i == 1) { return read(); }
    }
    return 0;
}

/* @@@ stale Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ own Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ sibling Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ saved Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ same_type Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
