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

export {
    DiagramModel,
    DiagramKind,
    DiagramNodeSpec,
    DiagramEdgeSpec,
    DiagramSubgraph,
    SequenceParticipant,
    SequenceMessage,
    SequenceNote,
    SequenceFrame,
    SequenceActivation,
    GanttTask,
    PieSlice,
    ClassSpec,
    ClassRelation,
    ErEntity,
    ErRelation,
    NodeShape,
    EdgeKind,
    EndMarker,
    Direction,
} from "./model/diagram"

export { parseMermaid, extractMermaidBlocks } from "./mermaid/parse"

export {
    layoutDiagram,
    defaultLayoutOptions,
    LayoutOptions,
    PositionedDiagram,
    PositionedNode,
    PositionedEdge,
    PositionedFrame,
    Pt,
} from "./layout/layout"

export { TextMeasurer, TextSize, ParagraphTextMeasurer, makeFontCollection, useFontCollection } from "./layout/measure"

export { drawDiagram, DiagramTheme, defaultTheme } from "./render/draw"
export { renderDiagramToPng } from "./render/png"

export {
    interpolateDiagrams,
    revealDiagram,
    revealTotalMs,
    trimPolyline,
    pointAtPolylineFraction,
    resolveRevealTiming,
    DiagramProgress,
    InterpolatedDiagram,
    RevealTiming,
    DiagramAnimationOptions,
} from "./animation/interpolate"

export { Mermaid, Diagram, Flowchart, DiagramNode, DiagramEdge, Subgraph } from "./diagram"
export { AnimatedDiagram, SceneTransitionOptions } from "./animated"
export { PannableDiagram } from "./pannable"

export * from "./animatedGraph"
