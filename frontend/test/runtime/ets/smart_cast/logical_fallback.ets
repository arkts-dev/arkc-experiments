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

type Maybe<T> = T | null | undefined;

function fallback<T extends string>(x: Maybe<T>, other: T): T {
    return x || other;
}

function select(x: string): int { return 1; }
function select(x: Any): int { return 2; }

function byOr(x: string | undefined): int { return select(x || "fallback"); }
function byCondition(x: string | undefined): int { return select(x ? x : "fallback"); }

let calls = 0;
function countFallback(): boolean { calls++; return false; }
function call<T extends () => int>(fn: T): int {
    const chosen = fn || countFallback();
    return chosen();
}

function main() {
    arktest.assertEQ(call<() => int>(() => 7), 7);
    arktest.assertEQ(calls, 0);
    arktest.assertEQ(fallback<string>("yes", "no"), "yes");
    arktest.assertEQ(fallback<string>("", "no"), "no");
    arktest.assertEQ(fallback<string>(null, "no"), "no");
    arktest.assertEQ(fallback<string>(undefined, "no"), "no");
    arktest.assertEQ(byCondition(undefined), 1);
    arktest.assertEQ(byOr(undefined), 1);
}
