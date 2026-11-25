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

const n: number = neverFunction(), m: string = neverFunction();

function test(a: number, b: string) {
    
}

function neverFunction(): never {
  throw new Error("This function never returns");
}

test(n, m);

// Initializers execute in order; no later initializer or statement runs after neverFunction().
/* @@? 16:36 Warning Warning W0026: Unreachable statement. */
/* @@? 26:1 Warning Warning W0026: Unreachable statement. */
