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

// Compile-only API from before these method declarations were added.
// The runtime loads the real modules; it never loads this declaration file.

import * as Contracts from "@dep/contracts";

export declare namespace test1 {
    export class C implements Contracts.test1.I2, Contracts.test1.I3, Contracts.test1.I4, Contracts.test1.I5 {}
}

export declare namespace test2 {
    export class C implements Contracts.test2.I2, Contracts.test2.I3 {}
}

export declare namespace test3 {
    export class C implements Contracts.test3.I2, Contracts.test3.I3, Contracts.test3.I4, Contracts.test3.I5 {}
}

export declare namespace test4 {
    export class C implements Contracts.test4.I2, Contracts.test4.I3, Contracts.test4.I4 {}
}
