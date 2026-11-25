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

const p = Promise.resolve('hello');

p.then(obj => {
    const result = typeof obj.prop;
});

/* @@? 18:1 Error Semantic error ESE0127: No matching call signature for then(((p1: "hello") => undefined)) */
/* @@? 19:31 Error Semantic error ESE0087: Property 'prop' does not exist on type 'String' */

/* @@? 18:8 Error Semantic error ESE0046: Type '((p1: "hello") => undefined)' is not compatible with type '((p1: "hello") => PromiseLike<"hello">|"hello")' at index 1 */
