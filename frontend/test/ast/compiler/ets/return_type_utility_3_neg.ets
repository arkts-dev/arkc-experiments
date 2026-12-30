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

type Incorrect1 = ReturnType<string>;
type Incorrect2 = ReturnType<(()=>double) | int>;
type Incorrect3 = ReturnType<foo3>;
type Incorrect4 = ReturnType<()=>void>;
type Incorrect5 = ReturnType<null>;
type Incorrect6 = ReturnType<Any>;
type Incorrect7 = ReturnType<[()=>double, ()=>int]>;
type Incorrect8 = ReturnType<(()=>double| ()=>int)[]>;


function foo1<T>(a0: ReturnType<T>): void {}
function foo2<P extends Function>(a0: ReturnType<P>): P|undefined { return undefined; }
function foo3(): Int {}

class A {}

function main(): void {
    let a: A|undefined = foo2<() => A>(new A());
}

/* @@? 16:29 Error Semantic error ESE36530: Type 'String' is not a valid argument to 'ReturnType'. */
/* @@? 17:29 Error Semantic error ESE36530: Type '((() => Double))|Int' is not a valid argument to 'ReturnType'. */
/* @@? 18:30 Error Semantic error ESE0371: Cannot find type 'foo3'. */
/* @@? 20:29 Error Semantic error ESE36530: Type 'null' is not a valid argument to 'ReturnType'. */
/* @@? 21:29 Error Semantic error ESE36530: Type 'Any' is not a valid argument to 'ReturnType'. */
/* @@? 22:29 Error Semantic error ESE36530: Type '[(() => Double), (() => Int)]' is not a valid argument to 'ReturnType'. */
/* @@? 23:29 Error Semantic error ESE36530: Type 'Array<(() => Double|((() => Int)))>' is not a valid argument to 'ReturnType'. */
/* @@? 26:32 Error Semantic error ESE36530: Type 'T' is not a valid argument to 'ReturnType'. */
/* @@? 33:26 Error Semantic error ESE0318: Type '((() => A))|undefined' is not assignable to type 'A|undefined'. */
