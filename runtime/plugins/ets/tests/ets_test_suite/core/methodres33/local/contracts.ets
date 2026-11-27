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

import * as Contracts from "@dep/contracts";
import * as Implementation from "@dep/implementation";
import * as LocalImplementation from "@entry/implementation";
import * as LocalSubclass from "@entry/subclass";
import * as LocalSubclass2 from "@entry/subclass2";

export namespace test4 {
    export interface I1 {
        m(): string { return "I1" }
    }

    export interface I2 extends I1 {
        m(): string { return "I2" }
    }

    export interface I3 extends I1 {
        m(): string { return "I3" }
    }
}

export namespace test5 {
    export class A1 { }

    export interface I1 {
        m(x: A1): string { return "I1" }
    }

    export interface I2 extends I1 {
        m(x: Object): string { return "I2" }
    }

    export interface I3 extends I1 {
        m(x: A1): string { return "I3" }
    }
}
