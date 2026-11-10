/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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
import { QrCode, Ecc } from "arktsx.qr"
import { decodeFormatInfo } from "arktsx.qr"
import { FinderPatternResult } from "arktsx.qr"

export function main(): void {
    suite("QR Diagnostics") {
        test("format info decode matches encoder") {
            const qr: QrCode = QrCode.encodeText("Hello", Ecc.LOW)
            const grid: boolean[][] = qr.getGrid()
            const size: int = grid.length
            const patterns: FinderPatternResult[] = [
                new FinderPatternResult(3.0, 3.0, 1.0),
                new FinderPatternResult(size - 4.0, 3.0, 1.0),
                new FinderPatternResult(3.0, size - 4.0, 1.0),
            ]
            const formatInfo = decodeFormatInfo(grid, patterns)
            console.log("[DIAG] encoder ecl=" + qr.errorCorrectionLevel.ordinal.toString() +
                " mask=" + qr.mask.toString())
            console.log("[DIAG] decoder ecl=" + formatInfo.ecl.ordinal.toString() +
                " mask=" + formatInfo.maskPattern.toString())
            Assert.equal(formatInfo.maskPattern, qr.mask)
        }
    }
}
