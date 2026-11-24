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

function unknownArray(value: Object): string[] {
    if (value instanceof Array) {
        return value;
    }
    return [];
}

function genericArray<T>(value: T | string[]): string[] {
    if (value instanceof Array) {
        return value;
    }
    return [];
}

function genericReadonly<U>(value: U | ReadonlyArray<U>): ReadonlyArray<U> {
    if (value instanceof ReadonlyArray) {
        return value;
    }
    return [];
}

/* @@? 18:16 Error Semantic error ESE0091: Type 'Array<*>' is not compatible with the enclosing method's return type 'Array<String>' */
/* @@? 25:16 Error Semantic error ESE0091: Type '(T & Array<*>)|Array<String>' is not compatible with the enclosing method's return type 'Array<String>' */
/* @@? 32:16 Error Semantic error ESE0091: Type '(U & Readonly<ReadonlyArray<Any>>)|Readonly<ReadonlyArray<U>>' is not compatible with the enclosing method's return type 'Readonly<ReadonlyArray<U>>' */
