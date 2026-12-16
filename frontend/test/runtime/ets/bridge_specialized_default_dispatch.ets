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

interface Entry<T extends Object> { read(value: T): Object; }
interface Word extends Entry<string> { read(value: string): string { return "word"; } }
class Reader implements Word {}
class Own extends Reader { override read(value: string): string { return "own"; } }
interface More extends Word { read(value: string): string { return "more"; } }
class Next extends Reader implements More {}
interface Unrelated { read(value: string): string { return "other"; } }
class Both extends Reader implements Unrelated {}

function generic(x: Entry<string>): Object { return x.read("a"); }
function direct(x: Word): string { return x.read("a"); }
function other(x: Unrelated): string { return x.read("a"); }

function main() {
    arktest.assertEQ(generic(new Reader()), "word");
    arktest.assertEQ(generic(new Own()), "own");
    arktest.assertEQ(generic(new Next()), "more");
    arktest.assertEQ(direct(new Next()), "more");
    arktest.assertEQ(generic(new Both()), "word");
    arktest.assertEQ(other(new Both()), "other");
}
