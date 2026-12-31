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

module literal_class_requirements

literal class Base { readonly name: string }
literal class Derived extends Base {
    flag: boolean
    choice: int | undefined
    readonly code: int = 42
}

let a: Derived = /* @@ inherited */{ flag: true, choice: 1 }
let b: Derived = /* @@ primitive */{ name: "b", choice: 1 }
let c: Derived = /* @@ union */{ name: "c", flag: true }
let d: Derived = { name: "d", flag: true, choice: 1, /* @@ fixed */code: 2 }
let e = /* @@ empty */new Derived()
let f = /* @@ positional */new Base("name")

/* @@@ inherited Error Semantic error ESE0401: The object literal is missing property 'name' inherited from 'Base' by 'Derived'. */
/* @@@ primitive Error Semantic error ESE0400: The object literal is missing required property 'flag' of 'Derived'. */
/* @@@ union Error Semantic error ESE0400: The object literal is missing required property 'choice' of 'Derived'. */
/* @@@ fixed Error Semantic error ESE4002: Cannot assign to readonly field 'code'. */
/* @@@ empty Error Semantic error ESE0204: Type 'Derived' has no accessible constructor. */
/* @@@ positional Error Semantic error ESE0204: Type 'Base' has no accessible constructor. */
