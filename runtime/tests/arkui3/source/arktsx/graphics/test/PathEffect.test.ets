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
import { PathEffect, Path, PathStyle, Rect, PathDirection, Matrix33 } from "arktsx.graphics"

export function main(): void {
    suite("PathEffect") {
        test("makeDiscrete") {
            const effect = PathEffect.makeDiscrete(4, 2, 0)
            Assert.isDefined(effect)
        }

        // makeDash is skipped: native interop FATAL when passing ArrayBuffer

        test("makeCorner") {
            const effect = PathEffect.makeCorner(5)
            Assert.isDefined(effect)
        }

        test("makePath1D") {
            const path = Path.make()
            path.addRect(new Rect(0, 0, 4, 4), PathDirection.CLOCKWISE, 0)
            const effect = PathEffect.makePath1D(path, 10, 0, PathStyle.TRANSLATE)
            Assert.isDefined(effect)
        }

        test("makePath2D") {
            const path = Path.make()
            path.addRect(new Rect(0, 0, 4, 4), PathDirection.CLOCKWISE, 0)
            const matrix = Matrix33.create(1, 0, 0, 0, 1, 0, 0, 0, 1)
            const effect = PathEffect.makePath2D(matrix, path)
            Assert.isDefined(effect)
        }

        test("makeLine2D") {
            const matrix = Matrix33.create(1, 0, 0, 0, 1, 0, 0, 0, 1)
            const effect = PathEffect.makeLine2D(2, matrix)
            Assert.isDefined(effect)
        }

        test("makeSum") {
            const e1 = PathEffect.makeDiscrete(4, 2, 0)
            const e2 = PathEffect.makeCorner(5)
            const sum = PathEffect.makeSum(e1, e2)
            Assert.isDefined(sum)
        }

        test("makeCompose") {
            const outer = PathEffect.makeCorner(5)
            const inner = PathEffect.makeDiscrete(4, 2, 0)
            const composed = PathEffect.makeCompose(outer, inner)
            Assert.isDefined(composed)
        }
    }
}
