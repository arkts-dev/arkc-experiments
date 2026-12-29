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

// Compile-only API from before the tested abstract redeclaration.
// The runtime loads the unchanged real declarations, never this file.

import * as Contracts from "@dep/contracts";

export namespace test1 {
    export abstract class A implements Contracts.test1.I1 {
        constructor();
        m(): string
    }
}

export namespace test4a {
    export abstract class A implements Contracts.test4a.I1 {
        constructor();
        m(): string
    }
}

export namespace test4b {
    export abstract class A implements Contracts.test4b.I1 {
        constructor();
        m(): string
    }
}
