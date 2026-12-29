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
    Promise.all<int>(/* @@ allArg */slots);
    Promise.allSettled<int>(/* @@ settledArg */slots);
    Promise.any<int>(/* @@ anyArg */slots);
    Promise.race<int>(/* @@ raceArg */slots);
}

/* @@@ read Error Semantic error ESE0318: Type 'Int|undefined' cannot be assigned to type 'Int' */
/* @@@ allArg Error Semantic error ESE0046: Type 'FixedArray<(Int|undefined)>' is not compatible with type 'Iterable<PromiseLike<Int>|Int>' at index 1 */
/* @@@ settledArg Error Semantic error ESE0046: Type 'FixedArray<(Int|undefined)>' is not compatible with type 'Iterable<PromiseLike<Int>|Int>' at index 1 */
/* @@@ anyArg Error Semantic error ESE0046: Type 'FixedArray<(Int|undefined)>' is not compatible with type 'Iterable<PromiseLike<Int>|Int>' at index 1 */
/* @@@ raceArg Error Semantic error ESE0046: Type 'FixedArray<(Int|undefined)>' is not compatible with type 'Iterable<PromiseLike<Int>|Int>' at index 1 */
