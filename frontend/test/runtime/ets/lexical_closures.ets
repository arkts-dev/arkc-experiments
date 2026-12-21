/**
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

module lexical_closures

class Base<T> {
    readonly value: T;
    constructor(value: T) { this.value = value; }
    label(): string { return "base"; }
}
class Derived<T> extends Base<T> {
    constructor(value: T) { super(value); }
    override label(): string { return "derived"; }
    private read(): T { return this.value; }
    make<U>(value: U): (flag: boolean) => T | U {
        const outer = () => (flag: boolean): T | U => flag ? this.read() : value;
        return outer();
    }
    callBase(): () => string {
        const outer = () => () => super.label();
        return outer();
    }
}
function main(): void {
    const d = new Derived<int>(7);
    const select = d.make<string>("other");
    arktest.assertEQ(select(true), 7);
    arktest.assertEQ(select(false), "other");
    arktest.assertEQ(d.callBase()(), "base");
}
