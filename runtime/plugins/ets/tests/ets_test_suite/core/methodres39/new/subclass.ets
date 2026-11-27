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
import * as Implementation from "@dep/implementation";

export namespace test2 {
    export class B extends Implementation.test2.A implements Contracts.test2.I {
        m(x: Object): string { return "B.obj" }
        m(x: Contracts.test2.A1): string { return "B.a1" }
    }
}
