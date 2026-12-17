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

function invalidReturn(): Map<string, int> {
    return { "x": /* @@ badValue */"oops" };
}

function main(): void {
    const bad: Map<string, int> = { /* @@ badMap */...new Map<int, string>() };
    const other: Map<string, int> = { /* @@ notMap */...123 };
}

/* @@@ badValue Error Semantic error ESE0046: Type 'String' is not compatible with type 'Int' at index 2 */
/* @@@ badMap Error Semantic error ESE0046: Type 'Int' is not compatible with type 'String' at index 1 */
/* @@@ badMap Error Semantic error ESE0046: Type 'String' is not compatible with type 'Int' at index 2 */
/* @@@ notMap Error Semantic error ESE0393: Only a Map can be spread into a map literal. */
