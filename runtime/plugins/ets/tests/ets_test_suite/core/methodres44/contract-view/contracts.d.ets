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

// Compile the replacement classes against an earlier interface version.
// I3 still extends I1, but has not introduced its own m declaration yet.
// This file contributes no runtime classes. The loaded new-contracts module
// retains I3.m and the test's original conflicting hierarchy.
export declare namespace test3 {
    export interface I1 { default m(): string; }
    export interface I2 extends I1 { default m(): string; }
    export interface I3 extends I1 {}
}
