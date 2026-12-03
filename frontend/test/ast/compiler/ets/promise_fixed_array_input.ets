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

async function check(slots: FixedArray<int | undefined>) {
    const values = await Promise.all(slots);
    const n: int = /* @@ read */values[0];
    /* @@ all */Promise.all<int>(/* @@ allArg */slots);
    /* @@ settled */Promise.allSettled<int>(/* @@ settledArg */slots);
    /* @@ any */Promise.any<int>(/* @@ anyArg */slots);
    /* @@ race */Promise.race<int>(/* @@ raceArg */slots);
}

/* @@@ read Error Semantic error ESE0318: Type 'Int|undefined' cannot be assigned to type 'Int' */
/* @@@ all Error Semantic error ESE0127: No matching call signature for all(FixedArray<(Int|undefined)>) */
/* @@@ allArg Error Semantic error ESE0046: Type 'FixedArray<(Int|undefined)>' is not compatible with type 'Iterable<PromiseLike<Int>|Int>' at index 1 */
/* @@@ settled Error Semantic error ESE0127: No matching call signature for allSettled(FixedArray<(Int|undefined)>) */
/* @@@ settledArg Error Semantic error ESE0046: Type 'FixedArray<(Int|undefined)>' is not compatible with type 'Iterable<PromiseLike<Int>|Int>' at index 1 */
/* @@@ any Error Semantic error ESE0127: No matching call signature for any(FixedArray<(Int|undefined)>) */
/* @@@ anyArg Error Semantic error ESE0046: Type 'FixedArray<(Int|undefined)>' is not compatible with type 'Iterable<PromiseLike<Int>|Int>' at index 1 */
/* @@@ race Error Semantic error ESE0127: No matching call signature for race(FixedArray<(Int|undefined)>) */
/* @@@ raceArg Error Semantic error ESE0046: Type 'FixedArray<(Int|undefined)>' is not compatible with type 'Iterable<PromiseLike<Int>|Int>' at index 1 */
