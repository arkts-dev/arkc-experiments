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

export namespace test5 {
    export class C1 implements Contracts.test5.I4 { }

    export class C2 implements Contracts.test5.I5 {
        m(): string { throw new Error() }
    }

    export class C3 implements Contracts.test5.I2 { }

    export class C4 implements Contracts.test5.I1 { }

    export class C5 implements Contracts.test5.I2, Contracts.test5.I3 {
        m(): string { throw new Error() }
    }

    export class C6 implements Contracts.test5.I1, Contracts.test5.I2 { }

    export class C7 extends Contracts.test5.A1 implements Contracts.test5.I3 { }
}

export namespace test6 {
    export class C1 implements Contracts.test6.I4 { }

    export class C2 implements Contracts.test6.I6 {
        m(): string { throw new Error() }
    }

    export class C3 implements Contracts.test6.I7 {
        m(): string { throw new Error() }
    }

    export class C4 implements Contracts.test6.I4, Contracts.test6.I5 {
        m(): string { throw new Error() }
    }

    export class C5 implements Contracts.test6.I3, Contracts.test6.I5 {
        m(): string { throw new Error() }
    }

    export class C6 implements Contracts.test6.I3 {
        m(): string { throw new Error() }
    }

    export class C7 implements Contracts.test6.I2, Contracts.test6.I4 { }
}

export namespace test9 {
    export class C1 implements Contracts.test9.I5 {
        m(): string { throw new Error() }
    }
}
