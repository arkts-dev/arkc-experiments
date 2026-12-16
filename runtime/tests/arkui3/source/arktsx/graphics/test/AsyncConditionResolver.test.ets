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

import { Assert, Async } from "@koalaui/harness"
import { AsyncConditionResolver } from "arktsx.graphics"

export async function main(): Promise<void> {
    await Async.suite("AsyncConditionResolver", async () => {
        await Async.test("an explicit falsy result does not need a fallback", async () => {
            const numeric = AsyncConditionResolver.create<int>()
            const pendingNumber = numeric.result()
            numeric.resolve(0)
            Assert.equal(await pendingNumber, 0)

            const flag = AsyncConditionResolver.create<boolean>()
            const pendingFlag = flag.result()
            flag.resolve(false)
            Assert.isTrue(!(await pendingFlag))
            Assert.throws(() => AsyncConditionResolver.create<int>().resolve())
        })
    })
}
