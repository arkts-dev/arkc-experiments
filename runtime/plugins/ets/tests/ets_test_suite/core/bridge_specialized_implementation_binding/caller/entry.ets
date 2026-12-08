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

import { B, Entry } from "@dep/parents";
import { Child, Grandchild } from "@dep/children";

function throughEntry(value: Entry<B>): int { return value.read(new B()); }
function main() {
    // The declaration binds Entry<T>.read to Parent.read(T). Applying T = B
    // must preserve that binding even though both source inputs are now B.
    arktest.assertEQ(throughEntry(new Child()), 1);
    arktest.assertEQ(throughEntry(new Grandchild()), 1);
}
