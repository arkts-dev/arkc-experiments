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

function integer(callback: () => int): int { return callback(); }
function text(callback: () => string): int { return callback().length; }
overload choose { integer, text }

function ping(): void {}
function read(): int {
    ping();
    { return 7; }
}

function select(): int { return choose() { return "hello"; }; }

function make<T>(callback: () => T): T { return callback(); }

interface Entry { value: int }

function main(): void {
    arktest.assertEQ(select(), choose(() => "hello"));
    arktest.assertEQ(select(), 5);
    arktest.assertEQ(read(), 7);
    const text: string = make() { return "text"; };
    arktest.assertEQ(text, "text");
    const entry = ((read: () => Entry): Entry => read())() { return { value: 8 }; };
    arktest.assertTrue(entry instanceof Entry);
    arktest.assertEQ(entry.value, 8);
}
