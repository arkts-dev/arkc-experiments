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

interface Entry { value: string | undefined }

function pick<T>(entry: Entry, value: T): T { return value; }
function contextual<S, T>(context: S, entry: S, value: T): T { return value; }
class Example { value: string | undefined = undefined }

function clearedInline(): string {
    let value: string | undefined = "ok";
    return /* @@ inline */pick({value: (value = undefined)}, value);
}

function clearedBeforehand(): string {
    let value: string | undefined = "ok";
    const entry: Entry = {value: (value = undefined)};
    return /* @@ beforehand */pick(entry, value);
}

function clearedFromEarlierContext(): string {
    let value: string | undefined = "ok";
    return /* @@ earlier */contextual(new Example(), {value: (value = undefined)}, value);
}

/* @@@ inline Error Semantic error ESE0091: Type 'undefined' is not compatible with the enclosing method's return type 'String' */
/* @@@ beforehand Error Semantic error ESE0091: Type 'undefined' is not compatible with the enclosing method's return type 'String' */
/* @@@ earlier Error Semantic error ESE0091: Type 'undefined' is not compatible with the enclosing method's return type 'String' */
