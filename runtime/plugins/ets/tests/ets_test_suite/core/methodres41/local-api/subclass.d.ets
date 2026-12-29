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

import * as LocalContracts from "@entry/contracts";
import * as LocalImplementation from "@entry/implementation";

export namespace test5 {
    export class B extends LocalImplementation.test5.A {
        constructor();
        m(): string ;
    }
}
