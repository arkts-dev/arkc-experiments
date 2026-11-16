/*
 * Copyright (c) 2024-2026 Huawei Device Co., Ltd.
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
// Example of circular dependencies in namespaces

namespace NS1 {
    export let value = NS2.constant; // Error: Circular dependency
}

namespace NS2 {
    export let constant = NS1.value; // Error: Circular dependency
}

// The cycle is diagnosed at the declaration whose type query is repeated.
/* @@? 22:16 Error Semantic error ESE0308: Circular dependency detected for identifier: constant */
/* @@? 18:16 Error Semantic error ESE71336: Exported class property 'value' requires type annotation. */
/* @@? 22:16 Error Semantic error ESE71336: Exported class property 'constant' requires type annotation. */
