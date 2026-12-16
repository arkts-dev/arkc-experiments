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
import {
    DiagramKind,
    Direction,
    EdgeKind,
    EndMarker,
    NodeShape,
    parseMermaid,
} from "arktsx.diagram"
import { SvgIcons } from "arktsx.ui"
import { edgeKind, edgeLabel, findNode, shapeOf } from "./helpers"

export function main(): void {
    test("flowchart direction + nodes + edges", () => {
        const model = parseMermaid("flowchart LR\nA[Start] --> B{Decision}\nB -->|Yes| C[End]\nB -->|No| D[Retry]")
        Assert.equal(model.kind, DiagramKind.Flowchart)
        Assert.equal(model.direction, Direction.LeftRight)
        Assert.equal(model.nodes.length, 4)
        Assert.equal(model.edges.length, 3)
        Assert.equal(shapeOf(model, "B"), NodeShape.Diamond)
        Assert.equal(edgeLabel(model, "B", "C"), "Yes")
        Assert.equal(edgeKind(model, "B", "C"), EdgeKind.SolidArrow)
    })

    test("ampersand inside a node label is not a chain separator", () => {
        const model = parseMermaid("flowchart LR\nStart --> Visible{\"Node visible<br/>& in clip bounds?\"}\nVisible -->|No| Skip[\"Skip\"]")
        Assert.equal(model.nodes.length, 3)
        Assert.equal(model.edges.length, 2)
        const visible = findNode(model, "Visible")
        if (visible !== undefined) {
            Assert.equal(visible.label, "Node visible\n& in clip bounds?")
            Assert.equal(visible.shape, NodeShape.Diamond)
        } else {
            Assert.fail("node Visible missing")
        }
    })

    test("closing bracket inside a quoted label does not truncate it", () => {
        const model = parseMermaid("flowchart LR\nDeck[\"PresoDeck<br/>slides: PresoSlide[]\"] --> Slide[\"PresoSlide<br/>id: string\"]")
        const deck = findNode(model, "Deck")
        if (deck !== undefined) {
            Assert.equal(deck.label, "PresoDeck\nslides: PresoSlide[]")
        } else {
            Assert.fail("node Deck missing")
        }
    })

    test("explicit declaration wins over bare forward reference", () => {
        const model = parseMermaid("flowchart LR\nRecurse --> Post\nChildren -->|No| Post[\"Post-draw cleanup\"]")
        const post = findNode(model, "Post")
        if (post !== undefined) {
            Assert.equal(post.label, "Post-draw cleanup")
        } else {
            Assert.fail("node Post missing")
        }
    })

    test("node shapes are decoded", () => {
        const model = parseMermaid("flowchart TD\nA[rect]\nB(round)\nC([stadium])\nD[[sub]]\nE((circle))\nF{rhomb}\nG>flag]\nH[/para/]")
        Assert.equal(model.nodes.length, 8)
        Assert.equal(shapeOf(model, "A"), NodeShape.Rectangle)
        Assert.equal(shapeOf(model, "B"), NodeShape.Rounded)
        Assert.equal(shapeOf(model, "C"), NodeShape.Stadium)
        Assert.equal(shapeOf(model, "D"), NodeShape.Subroutine)
        Assert.equal(shapeOf(model, "E"), NodeShape.Circle)
        Assert.equal(shapeOf(model, "F"), NodeShape.Diamond)
        Assert.equal(shapeOf(model, "G"), NodeShape.Flag)
        Assert.equal(shapeOf(model, "H"), NodeShape.Parallelogram)
    })

    test("dotted and thick edges", () => {
        const model = parseMermaid("flowchart LR\nA -.-> B\nC ==> D\nE === F\nG --o H\nI --x J")
        Assert.equal(model.edges.length, 5)
        Assert.equal(edgeKind(model, "A", "B"), EdgeKind.DottedArrow)
        Assert.equal(edgeKind(model, "C", "D"), EdgeKind.ThickArrow)
        Assert.equal(edgeKind(model, "E", "F"), EdgeKind.ThickLine)
        Assert.equal(edgeKind(model, "G", "H"), EdgeKind.CircleArrow)
        Assert.equal(edgeKind(model, "I", "J"), EdgeKind.CrossArrow)
    })

    test("dotted line without arrowhead", () => {
        const model = parseMermaid("flowchart LR\nA -.- B")
        Assert.equal(model.edges.length, 1)
        Assert.equal(edgeKind(model, "A", "B"), EdgeKind.DottedLine)
    })

    test("bidirectional arrow and line", () => {
        // `<-->` (arrowheads both ends) must not be lexed as `-->` with a
        // stray `<` glued to the source, which would mint a phantom node.
        const model = parseMermaid("flowchart LR\nA <--> B\nC <---> D")
        Assert.equal(model.edges.length, 2)
        Assert.equal(model.nodes.length, 4)
        Assert.equal(edgeKind(model, "A", "B"), EdgeKind.BidirectionalArrow)
        Assert.equal(edgeKind(model, "C", "D"), EdgeKind.BidirectionalLine)
    })

    test("ampersand chains expand to multiple edges", () => {
        const model = parseMermaid("flowchart LR\nA --> B & C\nX & Y --> Z")
        Assert.equal(model.edges.length, 4)
        Assert.equal(edgeKind(model, "A", "B"), EdgeKind.SolidArrow)
        Assert.equal(edgeKind(model, "A", "C"), EdgeKind.SolidArrow)
        Assert.equal(edgeKind(model, "X", "Z"), EdgeKind.SolidArrow)
        Assert.equal(edgeKind(model, "Y", "Z"), EdgeKind.SolidArrow)
    })

    test("subgraphs group nodes", () => {
        const model = parseMermaid("flowchart TB\nsubgraph g1 [Group One]\nA --> B\nend\nC[Done]")
        Assert.equal(model.subgraphs.length, 1)
        Assert.equal(model.subgraphs[0].id, "g1")
        Assert.equal(model.subgraphs[0].title, "Group One")
        const nodeA = findNode(model, "A")
        const nodeC = findNode(model, "C")
        if (nodeA !== undefined) {
            Assert.equal(nodeA.subgraph, "g1")
        } else {
            Assert.fail("node A missing")
        }
        if (nodeC !== undefined) {
            Assert.equal(nodeC.subgraph, "")
        } else {
            Assert.fail("node C missing")
        }
    })

    test("br becomes a line break", () => {
        const model = parseMermaid("flowchart LR\nA[\"line one<br/>line two\"]")
        const nodeA = findNode(model, "A")
        if (nodeA !== undefined) {
            Assert.equal(nodeA.label, "line one\nline two")
        } else {
            Assert.fail("node A missing")
        }
    })

    test("sequence diagram participants and messages", () => {
        const model = parseMermaid("sequenceDiagram\nparticipant U as User\nparticipant S as Server\nU->>S: hello\nS-->>U: world")
        Assert.equal(model.kind, DiagramKind.Sequence)
        Assert.equal(model.participants.length, 2)
        Assert.equal(model.participants[0].id, "U")
        Assert.equal(model.participants[0].label, "User")
        Assert.equal(model.messages.length, 2)
        Assert.equal(model.messages[0].from, "U")
        Assert.equal(model.messages[0].to, "S")
        Assert.equal(model.messages[0].text, "hello")
        Assert.equal(model.messages[1].text, "world")
    })

    test("state diagram start/end and transitions", () => {
        const model = parseMermaid("stateDiagram-v2\n[*] --> Created: RunApplication()\nCreated --> Mounted: enter loop\nMounted --> [*]")
        Assert.equal(model.kind, DiagramKind.State)
        Assert.equal(model.nodes.length, 4)
        Assert.equal(model.edges.length, 3)
        let circleCount = 0
        for (let i = 0; i < model.nodes.length; i++) {
            if (model.nodes[i].shape === NodeShape.Circle) circleCount++
        }
        Assert.isTrue(circleCount >= 2)
    })

    test("gantt title, sections, tasks", () => {
        const model = parseMermaid("gantt\ntitle Plan\ndateFormat YYYY-MM-DD\nsection Phase 1\nTask A : a1, 2026-01-01, 5d\nTask B : b1, 2026-01-03, 2d\nsection Phase 2\nTask C : c1, 2026-01-06, 3d")
        Assert.equal(model.kind, DiagramKind.Gantt)
        Assert.equal(model.ganttTitle, "Plan")
        Assert.equal(model.ganttTasks.length, 3)
        Assert.equal(model.ganttTasks[0].name, "Task A")
        Assert.equal(model.ganttTasks[0].section, "Phase 1")
        Assert.equal(model.ganttTasks[2].section, "Phase 2")
        Assert.isTrue(model.ganttTasks[0].durationDays > 0)
    })

    test("gantt after dependency offsets the start day", () => {
        const model = parseMermaid("gantt\ndateFormat YYYY-MM-DD\nsection S\nTask A :a1, 2026-01-01, 5d\nTask B :b1, after a1, 3d")
        Assert.equal(model.ganttTasks.length, 2)
        const first = model.ganttTasks[0]
        const second = model.ganttTasks[1]
        Assert.equal(second.startDay, first.startDay + 5)
    })

    test("pie slices are parsed with a title", () => {
        const model = parseMermaid("pie title Pets\n\"Dogs\" : 386\n\"Cats\" : 85")
        Assert.equal(model.kind, DiagramKind.Pie)
        Assert.equal(model.pieTitle, "Pets")
        Assert.equal(model.pieSlices.length, 2)
        Assert.equal(model.pieSlices[0].label, "Dogs")
        Assert.isTrue(model.pieSlices[0].value == 386)
    })

    test("er entities and relationships parse markers", () => {
        const model = parseMermaid("erDiagram\nCUSTOMER {\nstring name\n}\nORDER {\nint id\n}\nCUSTOMER ||--o{ ORDER : places")
        Assert.equal(model.kind, DiagramKind.Er)
        Assert.equal(model.erEntities.length, 2)
        Assert.equal(model.erEntities[0].name, "CUSTOMER")
        Assert.equal(model.erEntities[0].attributes.length, 1)
        Assert.equal(model.erRelations.length, 1)
        const relation = model.erRelations[0]
        Assert.equal(relation.from, "CUSTOMER")
        Assert.equal(relation.to, "ORDER")
        Assert.equal(relation.fromMark, EndMarker.One)
        Assert.equal(relation.toMark, EndMarker.Many)
        Assert.equal(relation.identifying, true)
        Assert.equal(relation.label, "places")
    })

    test("class diagrams split members and methods and map markers", () => {
        const model = parseMermaid("classDiagram\nclass Animal {\n+int age\n+isMammal()\n}\nclass Duck {\n+swim()\n}\nAnimal <|-- Duck")
        Assert.equal(model.kind, DiagramKind.Class)
        Assert.equal(model.classes.length, 2)
        let memberCount = 0
        let methodCount = 0
        for (let i = 0; i < model.classes.length; i++) {
            if (model.classes[i].name === "Animal") {
                memberCount = model.classes[i].members.length
                methodCount = model.classes[i].methods.length
            }
        }
        Assert.equal(memberCount, 1)
        Assert.equal(methodCount, 1)
        Assert.equal(model.classRelations.length, 1)
        Assert.equal(model.classRelations[0].from, "Animal")
        Assert.equal(model.classRelations[0].to, "Duck")
        Assert.equal(model.classRelations[0].fromMark, EndMarker.HollowTriangle)
    })

    test("sequence frames and activations are recorded", () => {
        const model = parseMermaid("sequenceDiagram\nparticipant A\nparticipant B\nA->>+B: go\nloop retry\nB->>B: try\nend\nB-->>-A: done")
        Assert.equal(model.kind, DiagramKind.Sequence)
        Assert.equal(model.frames.length, 1)
        Assert.equal(model.frames[0].kind, "loop")
        Assert.equal(model.frames[0].text, "retry")
        Assert.equal(model.activations.length, 1)
        Assert.equal(model.activations[0].participant, "B")
    })

    test("er relationship cardinality variants and dashed links", () => {
        const model = parseMermaid("erDiagram\nA {\nint x\n}\nB {\nint y\n}\nA }|..o{ B : many")
        Assert.equal(model.erEntities.length, 2)
        Assert.equal(model.erRelations.length, 1)
        const relation = model.erRelations[0]
        Assert.equal(relation.fromMark, EndMarker.OneOrMany)
        Assert.equal(relation.toMark, EndMarker.Many)
        Assert.equal(relation.identifying, false)
        Assert.equal(relation.fromCard, "1..*")
        Assert.equal(relation.toCard, "0..*")
    })

    test("class relationship operators map composition, aggregation, dependency", () => {
        const model = parseMermaid("classDiagram\nclass A\nclass B\nclass C\nclass D\nA *-- B\nC o-- D\nB ..> C")
        Assert.equal(model.classRelations.length, 3)
        Assert.equal(model.classRelations[0].fromMark, EndMarker.FilledDiamond)
        Assert.equal(model.classRelations[1].fromMark, EndMarker.HollowDiamond)
        Assert.equal(model.classRelations[2].toMark, EndMarker.OpenArrow)
        Assert.equal(model.classRelations[2].dashed, true)
    })

    test("pie values accept comma separators", () => {
        const model = parseMermaid("pie\n\"A\" : 1,000\n\"B\" : 500")
        Assert.equal(model.pieSlices.length, 2)
        Assert.isTrue(model.pieSlices[0].value == 1000)
    })

    test("icon directive resolves a named SVG icon onto a node", () => {
        const model = parseMermaid("flowchart LR\nApp[\"Mini-app\"] --> Filter[\"Filter\"]\nicon App Lock")
        const app = findNode(model, "App")
        if (app !== undefined) {
            Assert.equal(app.icon, SvgIcons.Lock.valueOf())
        } else {
            Assert.fail("node App missing")
        }
        // The node named only by the second id is untouched.
        const filter = findNode(model, "Filter")
        if (filter !== undefined) {
            Assert.equal(filter.icon, undefined)
        }
    })

    test("icon directive passes a quoted raw path through verbatim", () => {
        const model = parseMermaid("flowchart LR\nA[Foo]\nicon A \"M0 0 L10 0 L10 10 Z\"")
        const node = findNode(model, "A")
        if (node !== undefined) {
            Assert.equal(node.icon, "M0 0 L10 0 L10 10 Z")
        } else {
            Assert.fail("node A missing")
        }
    })

    test("icon directive accepts a trailing hex color", () => {
        const model = parseMermaid("flowchart LR\nA[Foo]\nB[Bar]\nicon A Lock #2166D1\nicon B Lock")
        const a = findNode(model, "A")
        if (a !== undefined) {
            Assert.equal(a.icon, SvgIcons.Lock.valueOf())
            if (a.iconColor !== undefined) {
                Assert.isTrue(a.iconColor! == 0xFF2166D1.toInt())
            } else {
                Assert.fail("iconColor missing")
            }
        } else {
            Assert.fail("node A missing")
        }
        // Without the color token the icon resolves and the color stays unset.
        const b = findNode(model, "B")
        if (b !== undefined) {
            Assert.equal(b.icon, SvgIcons.Lock.valueOf())
            Assert.equal(b.iconColor, undefined)
        } else {
            Assert.fail("node B missing")
        }
    })

    test("icon directive rejects a malformed color as part of the name", () => {
        // `#21` is not 6/8 hex digits, so it is not a color token; the spec
        // `Lock #21` then resolves to nothing and the icon stays unset.
        const model = parseMermaid("flowchart LR\nA[Foo]\nicon A Lock #21")
        const node = findNode(model, "A")
        if (node !== undefined) {
            Assert.equal(node.icon, undefined)
        } else {
            Assert.fail("node A missing")
        }
    })

    test("icon directive with an unknown name leaves the icon unset", () => {
        const model = parseMermaid("flowchart LR\nA[Foo]\nicon A NotARealIcon")
        const node = findNode(model, "A")
        if (node !== undefined) {
            Assert.equal(node.icon, undefined)
        } else {
            Assert.fail("node A missing")
        }
    })

    test("icon directive applies to sequence participants by id", () => {
        const model = parseMermaid("sequenceDiagram\nparticipant A as Alice\nparticipant B as Bob\nicon A Lock\nA->>B: hi")
        Assert.equal(model.participants.length, 2)
        Assert.equal(model.participants[0].icon, SvgIcons.Lock.valueOf())
        Assert.equal(model.participants[1].icon, undefined)
    })

    test("icon directive applies to class boxes by name", () => {
        const model = parseMermaid("classDiagram\nclass Animal {\n+int age\n}\nicon Animal Lock")
        Assert.equal(model.classes.length, 1)
        Assert.equal(model.classes[0].icon, SvgIcons.Lock.valueOf())
    })

    test("icon directive applies to er entities by name", () => {
        const model = parseMermaid("erDiagram\nCUSTOMER {\nstring name\n}\nicon CUSTOMER Lock")
        Assert.equal(model.erEntities.length, 1)
        Assert.equal(model.erEntities[0].icon, SvgIcons.Lock.valueOf())
    })
}
