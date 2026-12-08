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

class Item { field: int = 1; read(): int { return 9; } }
function staleBoolean(value: Item | undefined): int {
    const present = value != undefined;
    value = undefined;
    if (present) { return /* @@ stale */value.read(); }
    return 0;
}
function replacedSource(value: Item | undefined): int {
    const other = value;
    value = undefined;
    if (other != undefined) { return /* @@ replaced */value.read(); }
    return 0;
}
function replacedBeforeCopy(value: Item | undefined, replace: boolean): int {
    const present = value != undefined;
    if (replace) { value = undefined; }
    const copy = value;
    if (present) { return /* @@ different_value */copy.read(); }
    return 0;
}
function genericBound<T>(value: T): string {
    const present = value != null;
    if (present) { return /* @@ generic */value.toString(); }
    return "nil";
}
function falsePayload(value: boolean | undefined): undefined {
    if (!value) { return /* @@ false_payload */value; }
    return undefined;
}
function unrelated(known: Item | undefined, unknown: Item | undefined): int {
    const present = known != undefined;
    if (present) { return /* @@ unrelated */unknown.read(); }
    return 0;
}
function readonlyCopy(value: Readonly<Item> | undefined): void {
    const other = value;
    if (other != undefined) { /* @@ readonly */value.field = 2; }
}
function localLoopValue(value: Item | undefined, again: boolean): int {
    const present = value != undefined;
    while (again) {
        const other = value;
        value = undefined;
        if (present) { return /* @@ loop */value.read(); }
    }
    return 0;
}
function replacedOnBreak(value: Item | undefined): int {
    const present = value !== undefined;
    while (true) {
        if (present) {
            value = undefined;
            break;
        }
        return 0;
    }
    return /* @@ replaced_on_break */value.read();
}

// A saved Boolean describes the value its initializer tested.
/* @@@ stale Error Semantic error ESE0010: Value is possibly nullish. */
/* @@@ replaced Error Semantic error ESE0010: Value is possibly nullish. */
/* @@@ different_value Error Semantic error ESE0010: Value is possibly nullish. */
/* @@@ loop Error Semantic error ESE0010: Value is possibly nullish. */
/* @@@ replaced_on_break Error Semantic error ESE0010: Value is possibly nullish. */
// Excluding nullish values from an unconstrained binder supplies no Object membership.
/* @@@ generic Error Semantic error ESE0087: Property 'toString' does not exist on type 'NonNullable<Any>' */
// False payloads are not nullish values.
/* @@@ false_payload Error Semantic error ESE0091: Type 'Boolean|undefined' is not compatible with the enclosing method's return type 'undefined' */
/* @@@ unrelated Error Semantic error ESE0010: Value is possibly nullish. */
/* @@@ readonly Error Semantic error ESE4002: Cannot assign to a readonly field field */
/* @@@ readonly Error Semantic error ESE0338: The 'Readonly' property cannot be reassigned. */

// Source order alone does not initialize a binding on another switch entry.
function skippedValue(value: Item | undefined, which: int): int {
    switch (which) {
        case 0:
            const other = value;
            break;
        case 1:
            if (value != undefined) { return /* @@ skipped_value */other.read(); }
            break;
    }
    return 0;
}
/* @@@ skipped_value Error Semantic error ESE0010: Value is possibly nullish. */
function skippedBoolean(value: Item | undefined, which: int): undefined {
    switch (which) {
        case 0:
            const present = value != undefined;
            break;
        case 1:
            if (!present) { return /* @@ skipped_boolean */value; }
            break;
    }
    return undefined;
}
/* @@@ skipped_boolean Error Semantic error ESE0091: Type 'Item|undefined' is not compatible with the enclosing method's return type 'undefined' */

function closureAfterArgumentWrite(): int {
    let value: Item | undefined = new Item();
    return ((unused: Item | undefined): int => /* @@ replaced_capture */value.read())(value = undefined);
}
/* @@@ replaced_capture Error Semantic error ESE0010: Value is possibly nullish. */

function closureBeforeValueReplacement(): int {
    let value: Item | undefined = new Item();
    const read = (): int => /* @@ replaced_later */value.read();
    value = undefined;
    return read();
}
/* @@@ replaced_later Error Semantic error ESE0010: Value is possibly nullish. */
