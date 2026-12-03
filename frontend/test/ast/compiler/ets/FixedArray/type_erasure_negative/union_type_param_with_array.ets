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

/*---
desc: The component class for this array literal depends on the type argument.
expected_out: Expected_CTE
name: fixed_array_type_erasure_union_type_param_with_array
tags:
- compile-only
- negative
---*/

function foo<T>(v: T): FixedArray<T | Array<int>> {
    return /* @@ allocation */[v]
}

/* @@@ allocation Error Semantic error ESE748216: Cannot determine the runtime array class for 'FixedArray<(T|Array<Int>)>'. */
