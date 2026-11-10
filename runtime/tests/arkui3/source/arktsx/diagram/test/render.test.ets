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

import { Assert, test } from "@koalaui/harness"
import { PictureRecorder, RoundedRectangle } from "arktsx.graphics"
import {
    defaultTheme,
    drawDiagram,
    layoutDiagram,
    makeFontCollection,
    ParagraphTextMeasurer,
    parseMermaid,
} from "arktsx.diagram"

export function main(): void {
    test("draws a flowchart to a picture", () => {
        const fontCollection = makeFontCollection()
        const measurer = new ParagraphTextMeasurer(fontCollection)
        const model = parseMermaid("flowchart LR\nA[Foo] --> B[Bar]")
        const positioned = layoutDiagram(model, measurer)
        const recorder = PictureRecorder.make()
        const canvas = recorder.beginRecording(0, 0, positioned.width, positioned.height)
        drawDiagram(canvas, RoundedRectangle.makeXYWH(0, 0, positioned.width, positioned.height), positioned, defaultTheme(), fontCollection)
        const picture = recorder.finishRecordingAsPicture()
        const cull = picture.cullRect
        Assert.isTrue(cull.right - cull.left > 0)
        Assert.isTrue(cull.bottom - cull.top > 0)
    })

    test("draws all four diagram kinds without error", () => {
        const fontCollection = makeFontCollection()
        const measurer = new ParagraphTextMeasurer(fontCollection)
        const sources: string[] = [
            "flowchart LR\nA --> B",
            "sequenceDiagram\nparticipant A\nA->>B: msg\nparticipant B\n",
            "stateDiagram-v2\n[*] --> A\nA --> [*]",
            "gantt\ntitle T\nsection S\nTask : t, 2026-01-01, 2d",
        ]
        for (let i = 0; i < sources.length; i++) {
            const model = parseMermaid(sources[i])
            const positioned = layoutDiagram(model, measurer)
            const recorder = PictureRecorder.make()
            const canvas = recorder.beginRecording(0, 0, positioned.width, positioned.height)
            drawDiagram(canvas, RoundedRectangle.makeXYWH(0, 0, positioned.width, positioned.height), positioned, defaultTheme(), fontCollection)
            recorder.finishRecordingAsPicture()
        }
        Assert.isTrue(true)
    })

    test("draws class, er, pie and framed sequence with non-zero bounds", () => {
        const fontCollection = makeFontCollection()
        const measurer = new ParagraphTextMeasurer(fontCollection)
        const sources: string[] = [
            "classDiagram\nclass A {\n+int x\n+run()\n}\nclass B {\n+walk()\n}\nA <|-- B\nB ..> C : depends",
            "erDiagram\nA {\nint x\n}\nB {\nint y\n}\nA ||--o{ B : has",
            "pie title P\n\"A\" : 3\n\"B\" : 1",
            "sequenceDiagram\nparticipant A\nparticipant B\nA->>+B: go\nloop retry\nB->>B: try\nend\nB-->>-A: done",
        ]
        for (let i = 0; i < sources.length; i++) {
            const model = parseMermaid(sources[i])
            const positioned = layoutDiagram(model, measurer)
            Assert.isTrue(positioned.width > 0)
            Assert.isTrue(positioned.height > 0)
            const recorder = PictureRecorder.make()
            const canvas = recorder.beginRecording(0, 0, positioned.width, positioned.height)
            drawDiagram(canvas, RoundedRectangle.makeXYWH(0, 0, positioned.width, positioned.height), positioned, defaultTheme(), fontCollection)
            const picture = recorder.finishRecordingAsPicture()
            const cull = picture.cullRect
            Assert.isTrue(cull.right - cull.left > 0)
            Assert.isTrue(cull.bottom - cull.top > 0)
        }
    })

    test("draws with a scale factor and a custom theme without error", () => {
        const fontCollection = makeFontCollection()
        const measurer = new ParagraphTextMeasurer(fontCollection)
        const model = parseMermaid("flowchart LR\nA[Foo] --> B[Bar]")
        const positioned = layoutDiagram(model, measurer)
        const customTheme = defaultTheme()
        customTheme.background = 0xFF000000.toInt()
        customTheme.nodeFill = 0xFFFF0000.toInt()
        const zooms: float[] = [0.5f, 1f, 2f, 0f]
        for (let i = 0; i < zooms.length; i++) {
            const recorder = PictureRecorder.make()
            const canvas = recorder.beginRecording(0, 0, positioned.width, positioned.height)
            drawDiagram(canvas, RoundedRectangle.makeXYWH(0, 0, positioned.width, positioned.height), positioned, customTheme, fontCollection, zooms[i])
            const picture = recorder.finishRecordingAsPicture()
            const cull = picture.cullRect
            Assert.isTrue(cull.right - cull.left > 0)
            Assert.isTrue(cull.bottom - cull.top > 0)
        }
    })

    test("draws icons inside flowchart, class and er boxes without error", () => {
        const fontCollection = makeFontCollection()
        const measurer = new ParagraphTextMeasurer(fontCollection)
        const sources: string[] = [
            "flowchart LR\nA[Foo] --> B[Bar]\nicon A Lock",
            "classDiagram\nclass A {\n+x()\n}\nicon A Lock",
            "erDiagram\nA {\nint x\n}\nicon A Lock",
            "sequenceDiagram\nparticipant A as Alice\nicon A Lock\nA->>B: hi",
        ]
        for (let i = 0; i < sources.length; i++) {
            const model = parseMermaid(sources[i])
            const positioned = layoutDiagram(model, measurer)
            const recorder = PictureRecorder.make()
            const canvas = recorder.beginRecording(0, 0, positioned.width, positioned.height)
            drawDiagram(canvas, RoundedRectangle.makeXYWH(0, 0, positioned.width, positioned.height), positioned, defaultTheme(), fontCollection)
            const picture = recorder.finishRecordingAsPicture()
            const cull = picture.cullRect
            Assert.isTrue(cull.right - cull.left > 0)
            Assert.isTrue(cull.bottom - cull.top > 0)
        }
    })
}
