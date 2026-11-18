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

class Cell<T> {
    choose(value: T): T { return value; }
}

function choose<T>(this: Cell<T>, value: int): int { return value + 1; }

class Host {
    run(prefix: string, action: () => string): string { return prefix + action(); }
}

function run(this: Host, action: () => int): int { return action() + 1; }

function main(): void {
    let strings = new Cell<string>();
    arktest.assertEQ(strings.choose("first"), "first");
    arktest.assertEQ(strings.choose(3), 4);
    arktest.assertEQ(strings.choose("last"), "last");
    let host = new Host();
    let first = host.run("a") { return "b"; };
    arktest.assertEQ(first, "ab");
    let extension = host.run() { return 7; };
    arktest.assertEQ(extension, 8);
    let last = host.run("c") { return "d"; };
    arktest.assertEQ(last, "cd");
}
