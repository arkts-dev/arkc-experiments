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

import { Missing, Other } from "@dep/types";
import { Parent, Reader } from "@dep/base";

// Neither signature type is supplied to the VM. Linking Child compares
// the descriptors in both files without loading either declaration.
class Child extends Parent implements Reader {
    override native read(value: Missing): Missing;
    native read(value: Object): Other;
    override marker(): int { return 2; }
}

function call(x: Parent): int { return x.marker(); }
arktest.assertEQ(call(new Child()), 2);
