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
    layoutDiagram,
    parseMermaid,
} from "arktsx.diagram"
import { CharMeasurer } from "./helpers"

// Representative Mermaid blocks: the first eight are extracted verbatim from
// docs/second-brain/ (the original four diagram types); the rest pin the newer
// diagram kinds and constructs that must keep working.
const SECOND_BRAIN_DIAGRAMS: string[] = [
`flowchart LR
    A[User Code<br/>.ets] --> B[arkts<br/>Compiler]
    B --> C[.abc Bytecode]
    C --> D[Ark VM<br/>Runtime]
    D --> E[Component<br/>Tree]
    E --> F[Memo<br/>Diffing]
    F --> G[Layout<br/>Engine]
    G --> H[Canvas<br/>Draw Calls]
    H --> I[Native<br/>Backend]
    I --> J[Screen]`,
`stateDiagram-v2
    [*] --> Created: RunApplication()
    Created --> Mounted: enter event loop
    Mounted --> Updating: state change / event
    Updating --> Mounted: memo diff + redraw
    Mounted --> Disposed: requestExit()
    Disposed --> [*]`,
`flowchart LR
    Start["CommonDrawer.draw()"] --> Visible{"Node visible<br/>& in clip bounds?"}
    Visible -->|No| Skip["Skip"]
    Visible -->|Yes| Transform["Apply transforms"]
    Transform --> BG["Draw background<br/>shadow → stroke"]
    BG --> Children{"Has children?"}
    Children -->|Yes| Clip["Clip to bounds<br/>(if clippable)"]
    Clip --> Recurse["Draw children<br/>recursively"]
    Recurse --> Post
    Children -->|No| Post["Post-draw cleanup"]
    Post --> Area["Update visible area<br/>for hit testing"]`,
`flowchart LR
    subgraph "UI Main Thread"
        Event["eventLoopIteration()"] --> Render["renderLoopIteration()"]
    end

    subgraph "UIWaiter (WakeupHub)"
        Hub["hub.wakeupAll()"]
    end

    subgraph "I/O Dispatcher (PipeWaiter)"
        IO["timers, callbacks"]
    end

    Hub -->|"pokeEvents()"| Event
    IO -->|"hub.wakeupAll()"| Hub
    Event -->|"uiWaiter.wakeupAll()"| Hub`,
`flowchart LR
    subgraph Current["Current: Cold Sequential"]
        E1["edit"] --> C1["compile:all<br/>(32 packages)"]
        C1 --> R1["~minutes"]
    end
    subgraph Target["Target: Reactive Incremental"]
        E2["edit<br/>(human or agent)"] --> D["kh daemon"]
        D --> P["dirty package(s)"]
        P --> R2["~seconds"]
    end
    style Current fill:#fee2e2,stroke:#dc2626
    style Target fill:#dcfce7,stroke:#16a34a`,
`sequenceDiagram
    autonumber
    participant U as User
    participant WS as grasp-server
    participant Skel as Skeleton pass (LLM)
    U->>WS: prompt
    WS->>Skel: skeleton + contract suffix
    WS->>U: createSurface + root Theme()
    Note over WS,Skel
    WS->>Skel: onSubtreeGeneration ×3`,
`gantt
    title kh-arkui3 Build Daemon — Implementation Plan
    dateFormat  YYYY-MM-DD
    section Phase 1 — Widgets
    ArkTSBuild widget           :p1a, 2026-08-11, 5d
    NinjaBuild widget           :p1b, 2026-08-11, 3d
    section Phase 2 — Dep Graph
    arkts.yml parser            :p2a, 2026-08-18, 3d
    DAG generation              :p2b, 2026-08-21, 4d`,
`flowchart LR
    User["User Prompt"] --> Chat["Chat App<br/>(arktsx/chat)"]
    Chat -->|"WebSocket"| Server["smarty server<br/>(smarty/)"]
    Server --> Smarty["SmartyServiceImpl"]
    Smarty --> Route["routeMessage()"]
    Route -->|"User Event?"| Event["handleUserEvent()<br/>(LLM-less)"]
    Route -->|"/command?"| Cmd["executeExplicitCommand()<br/>(LLM-less)"]
    Route -->|"Prompt?"| Orch["runOrchestration()<br/>(LLM agent loop)"]`,
`classDiagram
    class Animal {
        +int age
        +String gender
        +isMammal()
        +mate()
    }
    class Duck {
        +String beakColor
        +swim()
        +quack()
    }
    Animal <|-- Duck
    Duck ..> Water : depends on`,
`erDiagram
    CUSTOMER {
        string name
        string custNumber
    }
    ORDER {
        int orderNumber
    }
    CUSTOMER ||--o{ ORDER : places`,
`pie title Pets adopted by volunteers
    "Dogs" : 386
    "Cats" : 85
    "Rats" : 15`,
`sequenceDiagram
    participant U as User
    participant S as Server
    U->>+S: request
    loop retry up to 3
        S->>S: attempt
    end
    alt success
        S-->>U: 200 OK
    else failure
        S-->>U: 503
    end
    S-->>-U: done`,
`gantt
    title Plan
    dateFormat YYYY-MM-DD
    section Phase 1
    Task A :a1, 2026-01-01, 5d
    Task B :b1, after a1, 3d`,
]

export function main(): void {
    const measurer = new CharMeasurer()

    test("all extracted diagrams parse and lay out", () => {
        for (let i = 0; i < SECOND_BRAIN_DIAGRAMS.length; i++) {
            const model = parseMermaid(SECOND_BRAIN_DIAGRAMS[i])
            const positioned = layoutDiagram(model, measurer)
            Assert.isTrue(positioned.width > 0)
            Assert.isTrue(positioned.height > 0)
            const content = model.nodes.length + model.edges.length + model.messages.length + model.ganttTasks.length
                + model.classes.length + model.classRelations.length + model.erEntities.length + model.erRelations.length
                + model.pieSlices.length
            Assert.isTrue(content > 0)
        }
    })

    test("data-flow pipeline has 10 nodes and 9 edges", () => {
        const model = parseMermaid(SECOND_BRAIN_DIAGRAMS[0])
        Assert.equal(model.nodes.length, 10)
        Assert.equal(model.edges.length, 9)
    })

    test("subgraph titles lose their quotes", () => {
        const model = parseMermaid(SECOND_BRAIN_DIAGRAMS[3])
        Assert.equal(model.subgraphs.length, 3)
        let hasQuoted = false
        for (let i = 0; i < model.subgraphs.length; i++) {
            if (model.subgraphs[i].title.indexOf("\"") >= 0) hasQuoted = true
        }
        Assert.isFalse(hasQuoted)
    })

    test("edge labels lose their quotes", () => {
        const model = parseMermaid(SECOND_BRAIN_DIAGRAMS[7])
        for (let i = 0; i < model.edges.length; i++) {
            Assert.isFalse(model.edges[i].label.indexOf("\"") >= 0)
        }
    })
}
