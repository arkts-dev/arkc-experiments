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

interface First {}
interface Second {}
class Other implements First {}
class Special implements First, Second {}
interface I<T extends First> { read(value: T): int; }
interface J<T extends Second> { read(value: T): int; }
class Both implements I<Other>, J<Special> {
    read(value: Other): int { return 11; }
    read(value: Special): int { return 22; }
}
function readI(value: I<Other>, argument: Other): int { return value.read(argument); }
function readJ(value: J<Special>, argument: Special): int { return value.read(argument); }
class DispatchLeft implements I<Special> { read(value: Special): int { return 1; } }
class DispatchRight implements J<Special> { read(value: Special): int { return 2; } }
class Trace {
    code: int = 0;
    receiver(left: boolean): DispatchLeft | DispatchRight {
        this.code = this.code * 10 + 1;
        return left ? new DispatchLeft() : new DispatchRight();
    }
    argument(): Special { this.code = this.code * 10 + 2; return new Special(); }
}
function selected(trace: Trace, left: boolean): int {
    return trace.receiver(left).read(trace.argument());
}
class DispatchBox<T> {
    read(value: T): int { return 3; }
}
class OtherBox<T> {
    read(value: T): int { return 4; }
}
function genericClasses(value: DispatchBox<Special> | OtherBox<Special>, argument: Special): int {
    return value.read(argument);
}
class Shared<T> {
    code: int = 5;
    get count(): int { return this.code; }
    forward<U>(value: U): U { return value; }
}
function shared(value: Shared<string> | Shared<int>): int {
    value.code = 9;
    return value.code + value.count + value.forward<int>(17);
}
function readShared(value: Readonly<Shared<string>> | Readonly<Shared<int>>): int {
    return value.code + value.count;
}
class Counted { get count(): int { return 7; } }
function residual(value: Shared<string> | Shared<int> | Counted): int {
    return value.count;
}
function literals(value: "yes" | "no"): string { return value.toString(); }
class SharedKey<K, V> {
    key: K;
    constructor(key: K) { this.key = key; }
    echo(key: K): K { return key; }
    get selected(): K { return this.key; }
    set selected(key: K) { this.key = key; }
}
function sharedKey(value: SharedKey<string, string> | SharedKey<string, int>): string {
    value.key = "field";
    arktest.assertEQ(value.key, "field");
    value.selected = "accessor";
    arktest.assertEQ(value.selected, "accessor");
    return value.echo("method");
}
class PartialDispatch<T> { code: int = 5; key: T; }
function partial(value: Partial<PartialDispatch<string>> | Partial<PartialDispatch<int>>): int | undefined {
    return value.code;
}
function main() {
    const partialString: Partial<PartialDispatch<string>> = { code: 7 };
    const partialInt: Partial<PartialDispatch<int>> = { code: 9 };
    arktest.assertEQ(partial(partialString), 7);
    arktest.assertEQ(partial(partialInt), 9);
    arktest.assertEQ(sharedKey(new SharedKey<string, string>("initial")), "method");
    arktest.assertEQ(sharedKey(new SharedKey<string, int>("initial")), "method");
    arktest.assertEQ(readShared(new Shared<string>()), 10);
    arktest.assertEQ(readShared(new Shared<int>()), 10);
    arktest.assertEQ(residual(new Shared<string>()), 5);
    arktest.assertEQ(residual(new Counted()), 7);
    arktest.assertEQ(shared(new Shared<string>()), 35);
    arktest.assertEQ(shared(new Shared<int>()), 35);
    arktest.assertEQ(literals("yes"), "yes");
    arktest.assertEQ(literals("no"), "no");
    const both = new Both();
    arktest.assertEQ(readI(both, new Other()), 11);
    arktest.assertEQ(readJ(both, new Special()), 22);
    const first = new Trace();
    arktest.assertEQ(selected(first, true), 1);
    arktest.assertEQ(first.code, 12);
    const second = new Trace();
    arktest.assertEQ(selected(second, false), 2);
    arktest.assertEQ(second.code, 12);
    arktest.assertEQ(genericClasses(new DispatchBox<Special>(), new Special()), 3);
    arktest.assertEQ(genericClasses(new OtherBox<Special>(), new Special()), 4);
}
