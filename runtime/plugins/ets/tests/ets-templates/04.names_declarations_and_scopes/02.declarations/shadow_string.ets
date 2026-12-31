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

/*---
desc: A local String shadows the standard class and leaves the type of string literals unchanged.
---*/

class String {}

function main(): void {
    let local: String = new String()
    let text: string = "hello"
    arktest.assertTrue(local instanceof String)
    arktest.assertFalse(text instanceof String)
    arktest.assertTrue(text instanceof std.core.String)
}
