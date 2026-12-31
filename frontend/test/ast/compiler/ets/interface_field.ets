/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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

interface Todo {
    teTodo(todo1, {
        description: string;
    }

    function updateTodo(todo:Todo, fieldToUpdate: Todo) {
        return {...todo, ...fieldToUpdate };
    }

/* @@? 17:17 Error Syntax error ESY0194: This parameter requires an explicit type. */
/* @@? 17:19 Error Syntax error ESY0112: Expected an identifier. */
/* @@? 17:19 Error Syntax error ESY0194: This parameter requires an explicit type. */
/* @@? 17:19 Error Syntax error ESY0229: Expected ',' or ')'. */
/* @@? 18:22 Error Syntax error ESY0038: A label must precede a loop. */
/* @@? 18:22 Error Semantic error ESE134683: 'string' names a type and cannot be used as a value. */
/* @@? 21:5 Error Syntax error ESY0224: Expected an identifier, got 'function'. */
/* @@? 22:16 Error Semantic error ESE0062: An object literal requires a target type. */
/* @@? 34:1 Error Syntax error ESY0228: Expected '}'. */
