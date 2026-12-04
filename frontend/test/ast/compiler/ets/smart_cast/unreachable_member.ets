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

class Leaf {}

function statement(leaf: Leaf): int {
    if (false) {
        return leaf.missing();
    }
    return 7;
}

function conditional(leaf: Leaf): int {
    return false ? leaf.missing() : 7;
}

function nil(): null { return null; }
function unselected(): int {
    return nil() === null ? 1 : nil()!.toString().length;
}

/* @@? 19:16 Warning Warning W0026: Unreachable statement. */
/* @@? 20:21 Error Semantic error ESE0087: Property 'missing' does not exist on type 'Leaf' */
/* @@? 26:20 Warning Warning W0026: Unreachable statement. */
/* @@? 26:25 Error Semantic error ESE0087: Property 'missing' does not exist on type 'Leaf' */
/* @@? 31:33 Error Semantic error ESE0087: Property 'toString' does not exist on type 'never' */
/* @@? 31:33 Warning Warning W0014: Operand of the ensure-not-nullish expression is 'null' or 'undefined'. */

final class Holder {
    readonly leaf: Leaf | undefined;
    constructor(leaf: Leaf | undefined) { this.leaf = leaf; }
}

function absentField(holder: Holder): void {
    if (holder.leaf === undefined) {
        holder.leaf!.missing();
    }
}

/* @@? 48:22 Error Semantic error ESE0087: Property 'missing' does not exist on type 'Leaf' */

function savedGuard(): void {
    let leaf: Leaf | null = null;
    const present = leaf !== null;
    if (present) {
        leaf.missing();
    }
}

/* @@? 58:14 Error Semantic error ESE0087: Property 'missing' does not exist on type 'Leaf' */

function absentLocal(holder: Holder): void {
    const leaf = holder.leaf;
    if (leaf === undefined) {
        /* @@ local */leaf!.missing();
    }
}

/* @@@ local Warning Warning W0014: Operand of the ensure-not-nullish expression is 'null' or 'undefined'. */
/* @@? 67:29 Error Semantic error ESE0087: Property 'missing' does not exist on type 'Leaf' */
