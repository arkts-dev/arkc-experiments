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

type Choice = "yes" | "no";

function identity(x: Choice) { return x; }
function read(x: Choice): Choice { return identity(x); }
function choose(x: Choice, y: Choice, first: boolean) { return first ? x : identity(y); }
function branch(x: Choice, first: boolean) {
    if (first) { return x; }
    return "no" as Choice;
}

function fresh() { return "yes"; }
function mixed(x: Choice, first: boolean) { return first ? x : "other"; }
function domain(x: Choice): int { return 1; }
function domain(x: Any): int { return 2; }

function main() {
    arktest.assertEQ(read("yes"), "yes");
    arktest.assertEQ(read("no"), "no");
    arktest.assertEQ(domain(choose("yes", "no", false)), 1);
    arktest.assertEQ(domain(branch("yes", true)), 1);
    arktest.assertEQ(domain(fresh()), 2);
    arktest.assertEQ(domain(mixed("yes", false)), 2);
}
