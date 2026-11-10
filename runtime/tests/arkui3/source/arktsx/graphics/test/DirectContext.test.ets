/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

import { Assert, suite, test } from "@koalaui/harness"
import { DirectContext } from "arktsx.graphics"

export function main(): void {
    suite("DirectContext") {
        test("makeMock") {
            const ctx = DirectContext.makeMock()
            Assert.isDefined(ctx)
        }

        test("flush on mock context") {
            const ctx = DirectContext.makeMock()
            ctx.flush()
        }

        test("submit on mock context") {
            const ctx = DirectContext.makeMock()
            ctx.submit(false)
        }

        test("makeGL requires GPU") {
            try {
                const ctx = DirectContext.makeGL()
                Assert.isDefined(ctx)
            } catch (e) {
                // No GPU/GL context available — skip
                return
            }
        }
    }
}
