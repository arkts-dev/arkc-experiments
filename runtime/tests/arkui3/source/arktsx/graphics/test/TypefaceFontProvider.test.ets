/*
 * Copyright (c) 2025 Huawei Device Co., Ltd.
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
import { Typeface, TypefaceFontProvider, FontMgr } from "arktsx.graphics"

export function main(): void {
    suite("TypefaceFontProvider") {
        test("Check register default typeface") {
            const typefaceProvider = TypefaceFontProvider.make()
            const mgr = new FontMgr(typefaceProvider.ptr, false)
            Assert.equal(mgr.familiesCount, 0)

            const typeface = Typeface.makeDefault()
            const alias = "Default_Alias"
            typefaceProvider.registerTypeface(typeface, alias)

            Assert.equal(mgr.familiesCount, 1)
            const familyNames = mgr.familyNames
            Assert.equal(familyNames.length, 1)
            Assert.equal(familyNames[0], alias)
        }
    }
}
