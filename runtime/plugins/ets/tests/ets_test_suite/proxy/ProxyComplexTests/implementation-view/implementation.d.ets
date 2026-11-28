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

// Caller declarations retain the actual implementation hierarchy and headers.
// Their bodies were compiled using contract-view, not the current contracts.
import { Base, A, E4, E6, K4 } from "@proxy/interfaces";

export declare class AImpl implements A {
    foo(x: Base): double;
    foo(x: number): double;
}
export declare class AImplChild extends AImpl { foo(x: Object): double; }
export declare class EImpl implements E4, E6 {
    foo(x: Object): double;
    foo(x: char): double;
}
export declare class KImpl implements K4 {
    a: Int;
    c: Int;
    foo(a: Int): Int;
    foo(a: Base): Int;
}
