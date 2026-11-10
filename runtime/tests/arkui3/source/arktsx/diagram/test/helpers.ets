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

import { DiagramModel, DiagramNodeSpec, EdgeKind, NodeShape } from "arktsx.diagram"
import { PositionedDiagram, Pt, TextMeasurer, TextSize, useFontCollection } from "arktsx.diagram"
import { FontLoader } from "arktsx.ui"

/**
 * Point diagram text at the framework's font collection before any frame is
 * rendered. Its asset font manager resolves the files passed as
 * `runHeadlessTest({ fontFiles })`, while the diagram's own collection would
 * measure through the platform manager and pick up whatever faces the host has
 * installed — which is what made CI frames differ from the committed goldens.
 */
export function useGoldenFonts(): void {
    useFontCollection(FontLoader.fontCollection)
}

// Deterministic measurement (no font dependency) for layout tests.
export class CharMeasurer implements TextMeasurer {
    measureLine(text: string, fontSize: float): TextSize {
        return { width: text.length.toFloat() * fontSize * 0.6f, height: fontSize * 1.2f }
    }
}

export function findNode(model: DiagramModel, id: string): DiagramNodeSpec | undefined {
    for (let i = 0; i < model.nodes.length; i++) {
        if (model.nodes[i].id === id) return model.nodes[i]
    }
    return undefined
}

export function shapeOf(model: DiagramModel, id: string): NodeShape {
    const node = findNode(model, id)
    return node !== undefined ? node.shape : NodeShape.Rectangle
}

export function edgeKind(model: DiagramModel, from: string, to: string): EdgeKind {
    for (let i = 0; i < model.edges.length; i++) {
        if (model.edges[i].from === from && model.edges[i].to === to) return model.edges[i].kind
    }
    return EdgeKind.SolidArrow
}

export function edgeLabel(model: DiagramModel, from: string, to: string): string {
    for (let i = 0; i < model.edges.length; i++) {
        if (model.edges[i].from === from && model.edges[i].to === to) return model.edges[i].label
    }
    return ""
}

export function centerOf(positioned: PositionedDiagram, id: string): Pt | undefined {
    for (let i = 0; i < positioned.nodes.length; i++) {
        if (positioned.nodes[i].id === id) return { x: positioned.nodes[i].centerX, y: positioned.nodes[i].centerY }
    }
    return undefined
}
