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

import { DirectBuffer, writeBufferToFile } from "arktsx.io"
import { Libc } from "arktsx.libc"
import {
    defaultTheme,
    layoutDiagram,
    makeFontCollection,
    ParagraphTextMeasurer,
    parseMermaid,
    renderDiagramToPng,
} from "arktsx.diagram"
import { DIAGRAM_SOURCES } from "./sources"

export function main(): void {
    Libc.initCrashHandlers()
    const fontCollection = makeFontCollection()
    const measurer = new ParagraphTextMeasurer(fontCollection)
    for (let i = 0; i < DIAGRAM_SOURCES.length; i++) {
        const model = parseMermaid(DIAGRAM_SOURCES[i])
        const positioned = layoutDiagram(model, measurer)
        const data = renderDiagramToPng(positioned, defaultTheme(), fontCollection)
        if (data !== undefined) {
            const buffer = new DirectBuffer(data.writableData(), data.size, data)
            try {
                writeBufferToFile("/tmp/diagram-" + i + ".png", buffer)
            } finally {
                buffer.close()
            }
        }
    }
    console.log("[render-png] done")
}
