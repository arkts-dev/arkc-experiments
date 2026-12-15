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

function selected(x: string): int { return 1; }
function selected(x: Any): int { return 2; }

function check(x: string | int, flag: boolean) {
    const matched = "string" == typeof x;
    const name = "string";
    const tag = typeof x;
    arktest.assertEQ(matched ? selected(x) : 0, 1);
    arktest.assertEQ(!(typeof x === "string") ? 0 : selected(x), 1);
    arktest.assertEQ(tag === "string" ? selected(x) : 0, 2);
    arktest.assertEQ(typeof x == name ? selected(x) : 0, 2);
    arktest.assertEQ(typeof x === typeof name ? selected(x) : 0, 2);
    arktest.assertEQ("str" + "ing" === typeof x ? selected(x) : 0, 2);
    arktest.assertEQ((flag ? typeof x : "other") === "string" ? selected(x) : 0, 2);
    arktest.assertEQ("string" != typeof x ? 0 : selected(x), 2);
    arktest.assertEQ(typeof x !== "string" ? 0 : selected(x), 2);
}

function main() {
    check("abc", true);
}
