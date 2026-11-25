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

function text(): string { if (false) { return 2.5; } return "ok"; }
function scalar(): number { if (false) { return true; } return 2.5; }
function empty() { if (0) { return true; } }
function bare(): string { if (false) { return; } return "ok"; }
function nested(): string { if (false) { return (): number => 9; } return "ok"; }
function tail(): number { return 2.5; return new Object(); }
function integer(value: int): int { return value; }
function stringValue(value: string): string { return value; }
overload choose { integer, stringValue }
function definite() { if (1) { return true; } }
function main() {
    arktest.assertEQ(text(), "ok");
    arktest.assertEQ(scalar(), 2.5);
    arktest.assertEQ(empty(), undefined);
    arktest.assertEQ(bare(), "ok");
    arktest.assertEQ(nested(), "ok");
    arktest.assertEQ(tail(), 2.5);
    arktest.assertEQ(choose(3), 3);
    arktest.assertEQ(choose("ok"), "ok");
    arktest.assertTrue(definite());
    const action = () => { if (1) { return true; } };
    arktest.assertTrue(action());
}
