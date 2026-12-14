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

class Wide {
    read(key: Object): string { return "wide"; }
}
class Narrow {
    read(key: string): int { return 7; }
}
function read(x: Wide | Narrow, key: string): string | int {
    return x.read(key);
}

class Generic {
    read<T extends Object>(key: T): T { return key; }
}
function generic(x: Generic | Narrow): string | int {
    return x.read("a");
}
function reversed(x: Narrow | Generic): string | int {
    return x.read("a");
}

class GenericDefault {
    read<T = string>(key: Object): T | undefined { return undefined; }
}
function withDefault(x: GenericDefault | Narrow): string | int | undefined {
    return x.read("a");
}

class Base<T> {
    read(key: T): T { return key; }
}
class Derived extends Base<int> {
    override read(key: int): int { return key + 1; }
}
function bridged(x: Base<int> | Wide, key: int): int | string {
    return x.read(key);
}

class Small {
    read(): int { return 12; }
}
class Large {
    read(): long { return 34; }
}
function numeric(x: Small | Large): int | long { return x.read(); }
function boxedKind(x: Any): string {
    if (x instanceof Int) { return "int"; }
    if (x instanceof Long) { return "long"; }
    return "other";
}

class Empty {
    read(): void {}
}
class Fails {
    read(): never { throw new Error("expected"); }
}
function maybe(x: Small | Empty): int | undefined { return x.read(); }
function fallsThrough(x: Small | Fails): int { return x.read(); }

function main() {
    arktest.assertEQ(read(new Wide(), "a"), "wide");
    arktest.assertEQ(read(new Narrow(), "a"), 7);
    arktest.assertEQ(generic(new Generic()), "a");
    arktest.assertEQ(generic(new Narrow()), 7);
    arktest.assertEQ(reversed(new Generic()), "a");
    arktest.assertEQ(reversed(new Narrow()), 7);
    arktest.assertEQ(withDefault(new GenericDefault()), undefined);
    arktest.assertEQ(withDefault(new Narrow()), 7);
    arktest.assertEQ(bridged(new Derived(), 7), 8);
    arktest.assertEQ(bridged(new Wide(), 7), "wide");
    arktest.assertEQ(boxedKind(numeric(new Small())), "int");
    arktest.assertEQ(boxedKind(numeric(new Large())), "long");
    arktest.assertEQ(maybe(new Empty()), undefined);
    arktest.assertEQ(maybe(new Small()), 12);
    arktest.assertEQ(fallsThrough(new Small()), 12);
    let caught = false;
    try { fallsThrough(new Fails()); } catch (error) { caught = true; }
    arktest.assertTrue(caught);
}
