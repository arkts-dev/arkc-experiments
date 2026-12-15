/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

function check(flag: boolean, init: Leaf): void {
    let a: Leaf;
    if (flag) a = init;
    const p = /* @@ partial */a != null;
    let b: Leaf;
    const q = undefined == /* @@ reversed */b;
    let c: Leaf;
    const r = /* @@ strict */c === undefined;
    let d: Leaf;
    const s = null !== /* @@ strictReversed */d;
    let assigned: Leaf | undefined;
    if (flag) assigned = init;
    else assigned = undefined;
    if (assigned != null) {
        const ok: Leaf = assigned;
    }
}

/* @@@ partial Error Semantic error ESE0375: Variable 'a' is used before being assigned. */
/* @@@ reversed Error Semantic error ESE0375: Variable 'b' is used before being assigned. */
/* @@@ strict Error Semantic error ESE0375: Variable 'c' is used before being assigned. */
/* @@@ strictReversed Error Semantic error ESE0375: Variable 'd' is used before being assigned. */
