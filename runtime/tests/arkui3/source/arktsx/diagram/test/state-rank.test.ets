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

import { Assert, test } from "@koalaui/harness"
import { layoutDiagram, parseMermaid, TextMeasurer, TextSize } from "arktsx.diagram"

class CharMeasurer implements TextMeasurer {
    measureLine(text: string, fontSize: float): TextSize {
        return { width: text.length.toFloat() * fontSize * 0.6f, height: fontSize * 1.2f }
    }
}

export function main(): void {
    test("cycle does not inflate ranks", () => {
        const d = parseMermaid("stateDiagram-v2\n[*] --> Created: RunApplication()\nCreated --> Mounted: enter event loop\nMounted --> Updating: state change / event\nUpdating --> Mounted: memo diff + redraw\nMounted --> Disposed: requestExit()\nDisposed --> [*]")
        const p = layoutDiagram(d, new CharMeasurer())
        // 6 nodes across 5 ranks; a Bellman-Ford cycle blow-up would push
        // the height far beyond ~500px. Assert it stays reasonable.
        Assert.equal(d.nodes.length, 6)
        Assert.isTrue(p.height < 600)
    })
}
