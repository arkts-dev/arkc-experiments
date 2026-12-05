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

interface Entry<T> { value: T | undefined; }
class Base<T> implements Entry<T> { value: T | undefined = undefined; }
class Child extends Base<string> {}

function clear(x: Entry<string>) { x.value = undefined; }
function direct(x: Required<Base<string>>): Base<string> { return x; }
function inherited(x: Required<Child>): Base<string> { return x; }
function viaInterface(x: Required<Child>) { clear(x); }
function reverse(x: Child): Required<Base<string>> { return x; }
function nullable<T>(x: Partial<Required<Base<T>>>): Partial<Base<T>> { return x; }

/* @@? 21:67 Error Semantic error ESE0091: Type 'Required<Base<String>>' is not compatible with the enclosing method's return type 'Base<String>' */
/* @@? 22:63 Error Semantic error ESE0091: Type 'Required<Child>' is not compatible with the enclosing method's return type 'Base<String>' */
/* @@? 23:45 Error Semantic error ESE0127: No matching call signature for clear(Required<Child>) */
/* @@? 23:51 Error Semantic error ESE0046: Type 'Required<Child>' is not compatible with type 'Entry<String>' at index 1 */
/* @@? 24:61 Error Semantic error ESE0091: Type 'Child' is not compatible with the enclosing method's return type 'Required<Base<String>>' */
/* @@? 25:80 Error Semantic error ESE0091: Type 'Partial<Required<Base<T>>>' is not compatible with the enclosing method's return type 'Partial<Base<T>>' */

function guarded(x: Required<Child> | null) {
    if (x instanceof Child) {
        clear(x);
    }
}
/* @@? 36:9 Error Semantic error ESE0127: No matching call signature for clear(Required<Child>) */
/* @@? 36:15 Error Semantic error ESE0046: Type 'Required<Child>' is not compatible with type 'Entry<String>' at index 1 */
