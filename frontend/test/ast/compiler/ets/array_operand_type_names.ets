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

enum Code { A = 1 }
type Alias = Code;
namespace Names {
    export enum Count { A = 1 }
}

function check(values: FixedArray<int>): void {
    new FixedArray<int | undefined>(/* @@ size */Code);
    new FixedArray<int | undefined>(/* @@ alias */Alias);
    values[/* @@ index */Code];
    values[Names.Count];
    new FixedArray<int | undefined>(/* @@ width */Int);
    new FixedArray<Object>(1, /* @@ fill */Int);
    new FixedArray<int>(1, /* @@ enumFill */Code);
}

/* @@@ size Error Semantic error ESE0144: Enum name 'Code' used in the wrong context */
/* @@@ alias Error Semantic error ESE0144: Type name 'Alias' used in the wrong context */
/* @@@ index Error Semantic error ESE0144: Enum name 'Code' used in the wrong context */
/* @@? 26:18 Error Semantic error ESE0087: Property 'Count' does not exist on type 'Names' */
/* @@@ width Error Semantic error ESE395839: Class cannot be used as an object. */
/* @@@ fill Error Semantic error ESE395839: Class cannot be used as an object. */
/* @@@ enumFill Error Semantic error ESE0144: Enum name 'Code' used in the wrong context */
