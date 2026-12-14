/*
 * Copyright (c) 2023-2026 Huawei Device Co., Ltd.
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

let a = [1, 2, 3]
a[0] = /* @@ label */"1"

/* @@? 17:1 Error Semantic error ESE0127: No matching indexing signature for $_set(Int, String) */
/* @@? 17:3 Error Semantic error ESE0251: Cannot find index access method with the required signature. */
/* @@? 17:22 Error Semantic error ESE0046: Type 'String' is not compatible with type 'Int' at index 2 */
