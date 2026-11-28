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

import { Base, A, E4, E6, K4 } from "@proxy/interfaces";

export class AImpl implements A {
    override foo(x: Base): double { return 1.2 }
    override foo(x: number): double { return 100 }
}

export class AImplChild extends AImpl {
    override foo(x: Object): double { return 42 }
}

export class EImpl implements E4, E6 {
    foo(x: Object): double { return 777.111 }
    foo(x: char): double { return 777.222 }
}

export class KImpl implements K4 {
    a: Int
    c: Int
    override foo(a: Int): Int { return 1 }
    override foo(a: Base): Int { return 2 }
}
