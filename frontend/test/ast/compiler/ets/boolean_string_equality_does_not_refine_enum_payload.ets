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

enum Word { A = "a" }
function literal(value: Any): string | undefined {
    const same = value === "a";
    if (same) { return value; }
    return undefined;
}

function miss(value: Word | string): string {
    if (value === "a") { return value; }
    return /* @@ miss */value;
}

/* @@@ miss Error Semantic error ESE0091: Type 'Word|String' is not compatible with the enclosing method's return type 'String' */
