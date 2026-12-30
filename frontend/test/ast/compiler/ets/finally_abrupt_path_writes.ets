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

function catchReturnRunsFinally(flag: boolean): int {
    let x: string | null = "before";
    try { throw new Error("e"); }
    catch (e) { if (flag) { x = null; return 0; } x = "safe"; }
    finally { /* @@ finalInput */x.length; }
    return 1;
}
function breakRunsFinally(tag: string, flag: boolean): int {
    let x: string | null = "before";
    switch (tag) {
        case "set":
            try { if (flag) break; } finally { x = null; }
            x = "safe";
    }
    return /* @@ breakExit */x.length;
}
/* @@@ finalInput Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
/* @@@ breakExit Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */

function throwRunsFinally(x: string | undefined, fail: boolean, problem: Error): void {
    if (x === undefined) { return; }
    try {
        if (fail) { x = undefined; throw problem; }
    } finally {
        /* @@ throwing */x.length;
    }
}
/* @@@ throwing Error Semantic error ESE0010: This value may be 'null' or 'undefined'. */
