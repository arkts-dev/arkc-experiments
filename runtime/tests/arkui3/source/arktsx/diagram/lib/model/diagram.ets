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

export enum DiagramKind {
    Flowchart = 0,
    Sequence = 1,
    State = 2,
    Gantt = 3,
    Pie = 4,
    Er = 5,
    Class = 6,
}

export enum NodeShape {
    Rectangle = 0,
    Rounded = 1,
    Stadium = 2,
    Subroutine = 3,
    Cylinder = 4,
    Circle = 5,
    Diamond = 6,
    Flag = 7,
    Parallelogram = 8,
    ParallelogramAlt = 9,
    Trapezoid = 10,
    PieSlice = 11,
    ClassBox = 12,
    TextOnly = 13,
}

export enum EdgeKind {
    SolidArrow = 0,
    SolidLine = 1,
    DottedArrow = 2,
    DottedLine = 3,
    ThickArrow = 4,
    ThickLine = 5,
    CircleArrow = 6,
    CrossArrow = 7,
    BidirectionalArrow = 8,
    BidirectionalLine = 9,
}

// Endpoint decoration for relationship edges (ER crow's foot and class
// relationship markers). `None` = plain line end; the existing `EdgeKind`
// arrowheads continue to cover flowchart/sequence arrows.
export enum EndMarker {
    None = 0,
    One = 1,
    Many = 2,
    ZeroOrOne = 3,
    OneOrMany = 4,
    HollowTriangle = 5,
    FilledDiamond = 6,
    HollowDiamond = 7,
    OpenArrow = 8,
}

export enum Direction {
    LeftRight = 0,
    RightLeft = 1,
    TopDown = 2,
    BottomTop = 3,
}

export interface DiagramNodeSpec {
    id: string
    label: string
    shape: NodeShape
    subgraph: string
    fill: int
    stroke: int
    strokeWidth: float
    dashed: boolean
    // Optional SVG path `d` string (an SvgIcons member value) drawn inside the
    // box, left of the label.
    // @SuppressWarnings("optional-interface-property")
    icon?: string
    // Optional ARGB override for the icon glyph (else the theme's icon color).
    // @SuppressWarnings("optional-interface-property")
    iconColor?: int
}

export interface DiagramEdgeSpec {
    from: string
    to: string
    label: string
    kind: EdgeKind
}

export interface DiagramSubgraph {
    id: string
    title: string
}

export interface SequenceParticipant {
    id: string
    label: string
    // @SuppressWarnings("optional-interface-property")
    icon?: string
    // @SuppressWarnings("optional-interface-property")
    iconColor?: int
}

export interface SequenceMessage {
    from: string
    to: string
    text: string
    kind: EdgeKind
    openHead: boolean
}

export interface SequenceNote {
    text: string
    overLeft: string
    overRight: string
}

export interface GanttTask {
    name: string
    section: string
    startDay: int
    durationDays: float
    milestone: boolean
}

export interface PieSlice {
    label: string
    value: float
}

export interface ClassSpec {
    name: string
    members: string[]
    methods: string[]
    // @SuppressWarnings("optional-interface-property")
    icon?: string
    // @SuppressWarnings("optional-interface-property")
    iconColor?: int
}

export interface ClassRelation {
    from: string
    to: string
    label: string
    fromMark: EndMarker
    toMark: EndMarker
    dashed: boolean
}

export interface ErEntity {
    name: string
    attributes: string[]
    // @SuppressWarnings("optional-interface-property")
    icon?: string
    // @SuppressWarnings("optional-interface-property")
    iconColor?: int
}

export interface ErRelation {
    from: string
    to: string
    label: string
    fromMark: EndMarker
    toMark: EndMarker
    fromCard: string
    toCard: string
    identifying: boolean
}

// A sequence fragment region (`loop`/`alt`/`opt`/`par`/`critical`) spanning an
// inclusive range of message indices [startMsg, endMsg].
export interface SequenceFrame {
    kind: string
    text: string
    startMsg: int
    endMsg: int
}

// An activation bar on one participant's lifeline between two message rows.
export interface SequenceActivation {
    participant: string
    startMsg: int
    endMsg: int
}

export class DiagramModel {
    kind: DiagramKind = DiagramKind.Flowchart
    direction: Direction = Direction.TopDown
    nodes: DiagramNodeSpec[] = []
    edges: DiagramEdgeSpec[] = []
    subgraphs: DiagramSubgraph[] = []
    participants: SequenceParticipant[] = []
    messages: SequenceMessage[] = []
    notes: SequenceNote[] = []
    ganttTitle: string = ""
    ganttTasks: GanttTask[] = []
    pieTitle: string = ""
    pieSlices: PieSlice[] = []
    classes: ClassSpec[] = []
    classRelations: ClassRelation[] = []
    erEntities: ErEntity[] = []
    erRelations: ErRelation[] = []
    frames: SequenceFrame[] = []
    activations: SequenceActivation[] = []
}
