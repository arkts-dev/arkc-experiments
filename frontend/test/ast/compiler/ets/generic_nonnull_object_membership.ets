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

function consumeRelationObject(value: Object): string { return value.toString(); }
function returnRelationObject<T>(value: T): Object {
    if (value) { return value; }
    return new Object();
}
function passRelationObject<T>(value: T): string {
    if (value) { return consumeRelationObject(value); }
    return "empty";
}
function storeRelationObject<T>(value: T): string {
    if (value) {
        let stored: Object = value;
        return consumeRelationObject(stored);
    }
    return "empty";
}
async function genericReturn<T>(value: NonNullable<T>): Promise<Object> {
    return value;
}

/* @@? 18:25 Error Semantic error ESE0091: Type 'NonNullable<T>' is not compatible with the enclosing method's return type 'Object' */
/* @@? 22:25 Error Semantic error ESE0127: No matching call signature for consumeRelationObject(NonNullable<T>) */
/* @@? 22:47 Error Semantic error ESE0046: Type 'NonNullable<T>' is not compatible with type 'Object' at index 1 */
/* @@? 27:30 Error Semantic error ESE0318: Type 'NonNullable<T>' cannot be assigned to type 'Object' */
/* @@? 33:12 Error Semantic error ESE0091: Type 'NonNullable<T>' is not compatible with the enclosing method's return type 'Promise<Object>' */
