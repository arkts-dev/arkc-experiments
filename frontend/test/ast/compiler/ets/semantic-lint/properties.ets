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

interface Options {
    /* @@ optional */label?: string
    readonly /* @@ readonly */id?: int
    count: int | undefined
}

class First {
    /* @@ late */name!: string
    optional?: string
    size: int = 0
    run(): void {}
}

class Child extends First {
    constructor() { this.name = "ready"; }
}

class Base { protected name: string = "initial"; }
class Late extends Base {
    protected override /* @@ override */name!: string;
    constructor() { super(); this.name = "ready"; }
}

class Second {
    size: int = 1
    run(): void {}
}

function update(x: First | Second): int {
    /* @@ write */x.size = 2;
    /* @@ call */x.run();
    return /* @@ read */x.size;
}

function optional(x: First | Second | undefined): int | undefined {
    return /* @@ chain */x?.size;
}

function narrowed(x: First | Second): int {
    if (x instanceof First) {
        return x.size;
    }
    return x.size;
}

function index(x: FixedArray<int> | FixedArray<string>): int | string {
    return /* @@ index */x[0];
}

interface Quiet {
    // @SuppressWarnings("optional-interface-property")
    name?: string
}

class Silent {
    // @SuppressWarnings("late-initialization")
    name!: string
}

function quiet(x: First | Second): int {
    // @SuppressWarnings("union-call")
    x.run();
    // @SuppressWarnings("union-property")
    return x.size;
}

/* @@@ optional Warning Warning W1030304: Optional properties can hide missing implementations. Declare accessors explicitly. */
/* @@@ readonly Warning Warning W1030304: Optional properties can hide missing implementations. Declare accessors explicitly. */
/* @@@ late Warning Warning W651699: Initialize this property explicitly instead of using '!'. */
/* @@@ override Warning Warning W651699: Initialize this property explicitly instead of using '!'. */
/* @@@ write Warning Warning W73227: Narrow the union receiver before accessing this property. */
/* @@@ call Warning Warning W6529: Narrow the union receiver before calling this method. */
/* @@@ read Warning Warning W73227: Narrow the union receiver before accessing this property. */
/* @@@ chain Warning Warning W73227: Narrow the union receiver before accessing this property. */
/* @@@ index Warning Warning W73227: Narrow the union receiver before accessing this property. */
