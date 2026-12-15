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

function test(x: Any, tag: string): void {
    const a = /* @@ loose */typeof x == "string";
    const b = /* @@ strict */"number" === typeof x;
    const c = typeof x == tag;
    const d = typeof x != "boolean";
    const e = typeof x;
    const name = "string";
    const f = typeof x === name;
    const g = "str" + "ing" == typeof x;
    const h = typeof x === typeof tag;
    const i = "number" !== typeof x;
    // @SuppressWarnings("typeof-comparison")
    const silent = typeof x === "string";
}

/* @@@ loose Warning Warning W1188180: Use 'instanceof' for type tests. 'typeof' returns a string tag. */
/* @@@ strict Warning Warning W1188180: Use 'instanceof' for type tests. 'typeof' returns a string tag. */
