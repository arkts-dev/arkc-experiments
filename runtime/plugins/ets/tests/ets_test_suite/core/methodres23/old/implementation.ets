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

export namespace test3_i2 {
    export class C implements Contracts.test3_i2.I2 { m(): string { throw new Error() } }
}

export namespace test3_i3 {
    export class C implements Contracts.test3_i3.I3 { m(): string { throw new Error() } }
}

export namespace test4_i2 {
    export class D implements Contracts.test4_i2.I2 { m(): string { throw new Error() } }
}

export namespace test4_i3 {
    export class D implements Contracts.test4_i3.I3 { m(): string { throw new Error() } }
}

export namespace test4_i4 {
    export class D implements Contracts.test4_i4.I4 { m(): string { throw new Error() } }
}

export namespace test6_i1 {
    export class C3 implements Contracts.test6_i1.I5 { }
}

export namespace test6_i2 {
    export class C3 implements Contracts.test6_i2.I2 { m(): string { throw new Error() } }
}

export namespace test6_i3 {
    export class C3 implements Contracts.test6_i3.I3 { m(): string { throw new Error() } }
}
