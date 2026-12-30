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

function main(): void {
    const obj = new Object();
    Object.keys(obj);
    Object.values(obj);
    Object.entries(obj);
    Object.ownPropertyNames(obj);
    Object.getOwnPropertyNames(obj);
    Object.hasOwn(obj, "x");
    Object.hasOwn(obj, 0);
    obj.hasOwnProperty("x");
    obj.hasOwnProperty(0);
    Object.fromEntries(new Array<[string, Any]>());
    Object.assign(new Map<string, Any>(), obj);
}

/* @@? 18:12 Error Semantic error ESE0087: Property 'keys' does not exist on type 'Object'. */
/* @@? 19:12 Error Semantic error ESE0087: Property 'values' does not exist on type 'Object'. */
/* @@? 20:12 Error Semantic error ESE0087: Property 'entries' does not exist on type 'Object'. */
/* @@? 21:12 Error Semantic error ESE0087: Property 'ownPropertyNames' does not exist on type 'Object'. */
/* @@? 22:12 Error Semantic error ESE0087: Property 'getOwnPropertyNames' does not exist on type 'Object'. */
/* @@? 23:12 Error Semantic error ESE0087: Property 'hasOwn' does not exist on type 'Object'. */
/* @@? 24:12 Error Semantic error ESE0087: Property 'hasOwn' does not exist on type 'Object'. */
/* @@? 25:9 Error Semantic error ESE0087: Property 'hasOwnProperty' does not exist on type 'Object'. */
/* @@? 26:9 Error Semantic error ESE0087: Property 'hasOwnProperty' does not exist on type 'Object'. */
/* @@? 27:12 Error Semantic error ESE0087: Property 'fromEntries' does not exist on type 'Object'. */
/* @@? 28:12 Error Semantic error ESE0087: Property 'assign' does not exist on type 'Object'. */
