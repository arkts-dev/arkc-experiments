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

module closure_capture_identity
class Holder<T> {
    readonly value: T;
    constructor(value: T) { this.value = value; }
    nested<U>(fallback: U): (flag: boolean) => T | U {
        const outer = () => (flag: boolean): T | U => flag ? this.value : fallback;
        return outer();
    }
    get(): T { return this.value; }
}
function extension(this: Holder<string>, offset: int): () => string {
    const outer = () => () => this.value + offset.toString();
    return outer();
}
class Base {
    label(): string { return "base"; }
}
class Child extends Base {
    override label(): string { return "child"; }
    callback(): () => string { return () => super.label(); }
}
let evaluations = 0;
function instance(value: Holder<string>): Holder<string> { evaluations++; return value; }
function main(): void {
    arktest.assertEQ(new Child().callback()(), "base");
    const holder = new Holder<string>("a");
    const mixed = holder.nested<int>(17);
    arktest.assertEQ(mixed(true), "a");
    arktest.assertEQ(mixed(false), 17);
    const ext = holder.extension(5);
    arktest.assertEQ(ext(), "a5");
    const ref = instance(holder).get;
    arktest.assertEQ(ref(), "a");
    arktest.assertEQ(ref(), "a");
    arktest.assertEQ(evaluations, 1);
    let value = 2;
    const outer = () => () => ++value;
    const next = outer();
    {
        let value = 9;
        const nested = () => () => ++value;
        const inner = nested();
        arktest.assertEQ(next(), 3);
        arktest.assertEQ(inner(), 10);
        arktest.assertEQ(value, 10);
    }
    arktest.assertEQ(next(), 4);
    arktest.assertEQ(value, 4);
}
