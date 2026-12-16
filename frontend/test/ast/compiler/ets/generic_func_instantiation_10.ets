/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

function foo<T>(...a0: (T | undefined)[]): T | undefined { return a0[0]; }

function main() {
    let foo1 = foo<Double>
    let foo2: (...a0: (Double|undefined)[]) => Double|undefined = foo1
    let foo3: (a0?: Double, ...a1: (Double|undefined)[]) => Double|undefined = foo1
    let foo4: (a0?: Double, a1?: Double, ...a2: (Double|undefined)[]) => Double|undefined = foo1
}

/* @@? 21:80 Error Semantic error ESE0318: Type '((...p1: Array<Double|undefined>) => Double|undefined)' cannot be assigned to type '((p1?: Double|undefined, ...p2: Array<Double|undefined>) => Double|undefined)' */
/* @@? 22:93 Error Semantic error ESE0318: Type '((...p1: Array<Double|undefined>) => Double|undefined)' cannot be assigned to type '((p1?: Double|undefined, p2?: Double|undefined, ...p3: Array<Double|undefined>) => Double|undefined)' */
