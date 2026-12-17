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

abstract class WithValue<T> extends Enum {
    constructor() { super("name", 0); }
    abstract valueOf(): T;
}

class Entry extends WithValue<string> {
    override valueOf(): string { return "override"; }
    alias(): string { return "override"; }
}

function check(base: WithValue<string>, derived: Entry) {
    const method = base.valueOf;
    arktest.assertEQ(method(), "override");
    arktest.assertEQ(derived.valueOf(), "override");
    // The base reference selects a bridge with a different return descriptor.
    arktest.assertTrue(method === base.valueOf);
    arktest.assertFalse(method == derived.valueOf);
    arktest.assertFalse(derived.valueOf === method);
    arktest.assertFalse(method === derived.alias);
    arktest.assertFalse(method == new Entry().valueOf);
}

function main() {
    const x = new Entry();
    check(x, x);
}
