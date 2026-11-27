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

export declare namespace test2 {
    export class A1 {}

    export interface I {}
}

export declare namespace test3a {
    export interface I1 {}

    export interface I2 {}
}

export declare namespace test3b {
    export interface I1 {}

    export interface I2 {}
}

export declare namespace test5a {
    export interface I0 {}

    export interface I1 extends I0 {}

    export interface I2 extends I0 {}

    export interface I3 extends I1, I2 {}
}

export declare namespace test5b {
    export interface I0 {}

    export interface I1 extends I0 {}

    export interface I2 extends I0 {}

    export interface I3 extends I1, I2 {}
}

export declare namespace test5c {
    export interface I0 {}

    export interface I1 extends I0 {}

    export interface I2 extends I0 {}

    export interface I3 extends I1, I2 {}
}

export declare namespace test6a {
    export interface I0 {}

    export interface I1 extends I0 {}

    export interface I2 extends I0 {}
}

export declare namespace test6b {
    export interface I0 {}

    export interface I1 extends I0 {}

    export interface I2 extends I0 {}
}
