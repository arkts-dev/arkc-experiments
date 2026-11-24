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

function boundedInference<T extends D, D extends Number>(value: T, bound: D): T { return value; }
function chainedInference<T extends Number, F extends T, D extends F>(first: T, last: D, middle: F): D { return last; }

function main(): void {
    /* @@ bounded */boundedInference("text", 7);
    /* @@ chained */chainedInference(7, "last", 9);
}

/* @@@ bounded Error Semantic error ESE0127: No matching call signature for boundedInference("text", Double) */
/* @@@ bounded Error Semantic error ESE0228: Type argument '"text"|Double' should be a subtype of 'Double' constraint */
/* @@@ chained Error Semantic error ESE0127: No matching call signature for chainedInference(Double, "last", Double) */
/* @@@ chained Error Semantic error ESE0228: Type argument 'Double|"last"' should be a subtype of 'Double' constraint */
