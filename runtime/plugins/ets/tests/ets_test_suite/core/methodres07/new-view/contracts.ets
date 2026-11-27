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

export declare namespace test1 {
    export class A1 {}

    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}
}

export declare namespace test2_i2 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}
}

export declare namespace test2_i3 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}
}

export declare namespace test3 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}
}

export declare namespace test4 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I1 {}

    export interface I5 extends I2, I3, I4 {}
}

export declare namespace test5_c3_i1 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}
}

export declare namespace test5_c3_i2 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}
}

export declare namespace test5_c3_i3 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}
}

export declare namespace test5_c3_i4 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}
}

export declare namespace test5_c4_i1 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}

    export interface I5 extends I4 {}
}

export declare namespace test5_c4_i2 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}

    export interface I5 extends I4 {}
}

export declare namespace test5_c4_i3 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}

    export interface I5 extends I4 {}
}

export declare namespace test5_c4_i4 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}

    export interface I5 extends I4 {}
}

export declare namespace test5_c4_i5 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}

    export interface I5 extends I4 {}
}

export declare namespace test5_c5 {
    export interface I1 {}
}

export declare namespace test5_c6_i1 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}

    export interface I5 extends I4 {}
}

export declare namespace test5_c6_i4 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}

    export interface I5 extends I4 {}
}

export declare namespace test5_c6_i5 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}

    export interface I5 extends I4 {}
}

export declare namespace test5_c7_i1 {
    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}

    export interface I4 extends I2, I3 {}
}

export declare namespace test5_c8_i1 {
    export class C1 {}

    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}
}

export declare namespace test5_c8_i2 {
    export class C1 {}

    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}
}

export declare namespace test5_c8_i3 {
    export class C1 {}

    export interface I1 {}

    export interface I2 extends I1 {}

    export interface I3 extends I1 {}
}
