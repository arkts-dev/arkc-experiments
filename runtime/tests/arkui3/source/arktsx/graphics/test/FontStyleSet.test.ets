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
import { FontStyleSet, FontMgr } from "arktsx.graphics"

export function main(): void {
    suite("FontStyleSet") {
        test("makeEmpty") {
            const fss = FontStyleSet.makeEmpty()
            Assert.isDefined(fss)
        }

        test("matchFamily returns FontStyleSet") {
            const fontMgr = FontMgr.defaultMgr()
            const fss = fontMgr.matchFamily("sans-serif")
            Assert.isDefined(fss)
        }

        test("getStyle from matched family") {
            const fontMgr = FontMgr.defaultMgr()
            const fss = fontMgr.matchFamily("sans-serif")
            if (fss.count > 0) {
                const style = fss.getStyle(0)
                Assert.isDefined(style)
            }
        }

        test("getTypeface from matched family") {
            const fontMgr = FontMgr.defaultMgr()
            const fss = fontMgr.matchFamily("sans-serif")
            if (fss.count > 0) {
                const typeface = fss.getTypeface(0)
                Assert.isDefined(typeface)
            }
        }
    }
}
