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

function absent(x: Integral | undefined): undefined {
    if (!x) { return /* @@ zero */x; }
    return undefined;
}

function byTag(x: Numeric | Function): Function {
    if (typeof x === "int") { return /* @@ integer */x; }
    throw new Error();
}

function byValue(x: Integral | double): double {
    if (x == 1.0) { return /* @@ equal */x; }
    throw new Error();
}

function bySelfComparison(x: Floating | float): float {
    if (x !== x) { return /* @@ nan */x; }
    throw new Error();
}

/* @@@ zero Error Semantic error ESE0091: Type 'Integral|undefined' is not compatible with the enclosing method's return type 'undefined' */
/* @@@ integer Error Semantic error ESE0091: Type 'Numeric|Function' is not compatible with the enclosing method's return type 'Function' */
/* @@@ equal Error Semantic error ESE0091: Type 'Integral|Double' is not compatible with the enclosing method's return type 'Double' */
/* @@@ nan Error Semantic error ESE0091: Type 'Floating|Float' is not compatible with the enclosing method's return type 'Float' */
