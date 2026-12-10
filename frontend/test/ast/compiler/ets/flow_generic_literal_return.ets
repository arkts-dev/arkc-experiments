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


interface Entry<T> { value: T }

function second<T>(entry: Entry<T>, value: T): T { return value; }

function read(): string {
    let value: string | undefined = "ok";
    return /* @@ cleared */second({value: (value = undefined)}, value);
}

class Message { text: string = ""; }

function first<T>(value: T, example: T): T { return value; }

function readMessage(): Message {
    return /* @@ no_context_call */first(/* @@ no_context_literal */{text: "ok"}, new Message());
}

/* @@@ cleared Error Semantic error ESE0091: Type 'undefined' is not compatible with the enclosing method's return type 'String' */
/* @@@ no_context_call Error Semantic error ESE0127: No matching call signature for first(..., Message) */
/* @@@ no_context_literal Error Semantic error ESE0062: need to specify target type for class composite */
