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

interface View { readonly value: int; }
class Base implements View {
    readonly value: int;
    static readonly shared: int;
    constructor() { this.value = 1; }
    static { Base.shared = 2; }
}
class Derived extends Base {
    constructor() {
        super();
        /* @@ inherited */this.value = 3;
        if (false) { /* @@ dead */this.value = 4; }
    }
    static { /* @@ inheritedStatic */Base.shared = 5; }
}
class StaticFrozen {
    static readonly value: int;
    static {
        StaticFrozen.value = 1;
        const closure = (): void => { /* @@ staticClosure */StaticFrozen.value = 2; };
    }
}
class Frozen {
    readonly value: int;
    constructor(other: Frozen | undefined = undefined) {
        this.value = 1;
        if (other != undefined) {
            /* @@ other */other.value = 2;
            /* @@ update */other.value++;
            /* @@ compound */other.value += 3;
        }
        const closure = (): void => { /* @@ closure */this.value = 4; };
    }
}

/* @@@ inherited Error Semantic error ESE4002: Cannot assign to readonly field 'value'. */
/* @@@ dead Error Semantic error ESE4002: Cannot assign to readonly field 'value'. */
/* @@@ inheritedStatic Error Semantic error ESE4002: Cannot assign to readonly field 'shared'. */
/* @@@ staticClosure Error Semantic error ESE4002: Cannot assign to readonly field 'value'. */
/* @@@ other Error Semantic error ESE4002: Cannot assign to readonly field 'value'. */
/* @@@ update Error Semantic error ESE4002: Cannot assign to readonly field 'value'. */
/* @@@ compound Error Semantic error ESE4002: Cannot assign to readonly field 'value'. */
/* @@@ closure Error Semantic error ESE4002: Cannot assign to readonly field 'value'. */

/* @@? 27:20 Warning Warning W0026: Unreachable statement. */
