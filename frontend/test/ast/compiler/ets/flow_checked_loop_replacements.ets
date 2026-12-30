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
function consume(first: Item | undefined, second: Item | undefined): void {}
function maybeItem(): Item | undefined { return new Item(); }

// A later iteration can read the undefined value stored by the previous one.
function cleared(limit: int): void {
    let item: Item | undefined = new Item();
    while (limit-- > 0) {
        /* @@ header_clear */item.value;
        item = undefined;
    }
}

// The write to input invalidates the earlier non-nullish predicate.
function changedGuard(limit: int, input: Item | undefined): void {
    let item: Item | undefined = new Item();
    while (limit-- > 0) {
        /* @@ guard_killed */item.value;
        if (input != undefined) {
            input = undefined;
            item = input;
        }
    }
}

// Checking the whole call early must retain both nested assignment effects.
function nestedWrite(limit: int): void {
    let item: Item | undefined = new Item();
    let other: Item | undefined = new Item();
    while (limit-- > 0) {
        item.value;
        consume(item = new Item(), other = undefined);
        /* @@ nested_clear */other.value;
    }
}

// The call's declared result includes undefined, regardless of its current body.
function declaredResult(limit: int): void {
    let item: Item | undefined = new Item();
    while (limit-- > 0) {
        /* @@ declared_result */item.value;
        item = maybeItem();
    }
}

function nullableIteration(values: Array<Item | undefined>): void {
    let item: Item | undefined = new Item();
    for (let next of values) {
        /* @@ nullable_iteration */item.value;
        item = next;
    }
}

// The Boolean initializer cannot establish a fact about a replaced input.
function replacedAlias(limit: int, input: Item | undefined): void {
    const present = input != undefined;
    input = undefined;
    let item: Item | undefined = new Item();
    while (limit-- > 0) {
        if (present) {
            /* @@ replaced_alias */input.value;
            item = new Item();
        }
    }
}

// An invalid target must remain a diagnostic when refined locals cause CFG
// preparation before iteration-binding validation.
class FieldTarget {
    value: int = 0;
    check(values: int[]): void {
        let item: Item | undefined = new Item();
        for (/* @@ field_target */this.value of values) {
            item = new Item();
        }
    }
}

class CaptureRoot {}
class CaptureLeaf extends CaptureRoot {
    read(): CaptureLeaf { return this; }
}
function replacedCapture(): CaptureRoot {
    let value: CaptureRoot = new CaptureLeaf();
    let result: CaptureRoot = new CaptureLeaf();
    for (let i: int = 0; i < 2; ++i) {
        result = ((): CaptureLeaf => value.read())();
        value = new CaptureRoot();
    }
    return result;
}

/* @@@ header_clear Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ guard_killed Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ nested_clear Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ declared_result Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ nullable_iteration Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ replaced_alias Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ field_target Error Semantic error ESE0099: Cannot determine the iterator type for this 'for...of' loop. */
/* @@? 102:44 Error Semantic error ESE0087: Property 'read' does not exist on type 'CaptureRoot'. */
