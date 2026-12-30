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

export function foo() {
    interface A{
        s:string
    }

    let a:A = {s:""}
}

/* @@? 16:1 Error Semantic error ESE71336: Exported function 'foo' requires a type annotation. */
/* @@? 17:5 Error Syntax error ESY0040: Interface declarations are not allowed here. */
/* @@? 21:11 Error Semantic error ESE0371: Cannot find type 'A'. */
