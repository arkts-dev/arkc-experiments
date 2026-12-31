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

import { InvalidStoreAccessError as StandardStoreError } from "std/core"

// The generated default setter must still throw the standard exception.
class InvalidStoreAccessError extends Error {}

interface Explicit {
    name: string | undefined;
}

interface Optional {
    // @SuppressWarnings("optional-interface-property")
    name?: string;
}

class A implements Explicit { name: string | undefined = undefined; }
class B implements Optional {}

class Storage<T> {
    name: T | undefined;
    constructor(value: T) { this.name = value; }
}

class Inherited extends Storage<string> implements Optional {
    constructor() { super("stored"); }
}

interface Readable<T> {
    // @SuppressWarnings("optional-interface-property")
    readonly name?: T;
}

class Present implements Readable<string> {
    readonly name: string | undefined = "present";
}

function read(value: Readable<string>): string | undefined { return value.name; }

function update(value: Optional): void {
    arktest.assertEQ(value.name, "stored");
    value.name = "updated";
}

function checkExplicit(x: Explicit): void {
    arktest.assertEQ(x.name, undefined);
    x.name = "new";
    arktest.assertEQ(x.name, "new");
}

function checkOptional(x: Optional): void {
    arktest.assertEQ(x.name, undefined);
    arktest.expectThrow(() => { x.name = "new"; }, (e) => e instanceof StandardStoreError);
}

function main(): void {
    checkExplicit(new A());
    checkOptional(new B());
    const inherited = new Inherited();
    update(inherited);
    arktest.assertEQ(inherited.name, "updated");
    arktest.assertEQ(read(new Present()), "present");
    const omitted: Optional = {};
    omitted.name = "stored";
    arktest.assertEQ(omitted.name, "stored");
}
