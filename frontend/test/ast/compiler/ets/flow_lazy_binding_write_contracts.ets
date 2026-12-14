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

class Item {}

function incompatibleString(count: int): string {
    let result = "";
    while (count > 0) {
        let selected: string | undefined = undefined;
        selected = /* @@ scalar */42;
        result = selected ?? "";
        count--;
    }
    return result;
}

function incompatibleGeneric<T extends Object>(count: int): T | undefined {
    let result: T | undefined = undefined;
    while (count > 0) {
        let selected: T | undefined = undefined;
        selected = /* @@ generic */new Item();
        result = selected;
        count--;
    }
    return result;
}

/* @@@ scalar Error Semantic error ESE0318: Type 'Int' cannot be assigned to type 'String|undefined' */
/* @@@ generic Error Semantic error ESE0318: Type 'Item' cannot be assigned to type 'T|undefined' */
/* @@? 23:18 Warning Warning W1068706: result of the nullish-coalescing expression is equal to its right-hand-side expression value. */
