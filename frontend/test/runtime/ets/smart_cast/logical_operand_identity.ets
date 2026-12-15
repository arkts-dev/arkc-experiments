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

function coalesce(x: int): Any { return x ?? 1n; }
function disjunction(x: bigint): bigint | int { return x || 7; }
function conjunction(x: bigint): bigint | int { return x && 7; }

function main() {
    arktest.assertTrue(coalesce(0) instanceof int);
    arktest.assertEQ(coalesce(0), 0);
    arktest.assertEQ(disjunction(0n), 7);
    arktest.assertEQ(disjunction(1n), 1n);
    arktest.assertEQ(conjunction(0n), 0n);
    arktest.assertEQ(conjunction(1n), 7);
}
