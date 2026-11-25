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

function choose<T>(first: T, second: T): T { return first ?? second; }
class Choice {
    choose<T>(first: T, second: T): T { return first ?? second; }
}
function pair<T>(first: T, second: T): Array<T> { return [first, second]; }
function main() {
    const fallback = new Object();
    const method = new Choice();
    arktest.assertEQ(choose("a", "b"), "a");
    arktest.assertEQ(choose(null, 1), 1);
    arktest.assertTrue(choose(42, fallback) instanceof Int);
    arktest.assertEQ(choose("text", fallback), "text");
    arktest.assertEQ(method.choose("a", "b"), "a");
    arktest.assertEQ(method.choose(null, 1), 1);
    arktest.assertTrue(method.choose(42, fallback) instanceof Int);
    arktest.assertEQ(method.choose("text", fallback), "text");
    const nils = pair(null, undefined);
    arktest.assertEQ(nils[0], null);
    arktest.assertEQ(nils[1], undefined);
    arktest.assertEQ(pair("first", "second")[1], "second");
}
