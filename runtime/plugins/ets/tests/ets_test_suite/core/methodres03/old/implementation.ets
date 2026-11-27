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

export namespace test3 {
    export class C1 {
        m(): string { throw new Error() }
    }
}

export namespace test4 {
    export class C1 {
        m(x: Contracts.test4.A1): string { throw new Error() }
    }
}

export namespace test5 {
    export abstract class C1 implements Contracts.test5.I1 {
        m(): string { throw new Error() }
    }
}

export namespace test6 {
    export class C1 {
        m(): string { throw new Error() }
    }
}

export namespace test7 {
    export abstract class C1 implements Contracts.test7.I1 {
        m(): string { throw new Error() }
    }
}
