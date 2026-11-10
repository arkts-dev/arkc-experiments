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

// Sample Mermaid sources shared by the interactive demo and the PNG renderer.

export const FLOWCHART_SOURCE: string = `flowchart LR
    Start["CommonDrawer.draw()"] --> Visible{"Node visible<br/>& in clip bounds?"}
    Visible -->|No| Skip["Skip"]
    Visible -->|Yes| Transform["Apply transforms"]
    Transform --> BG["Draw background<br/>shadow → stroke"]
    BG --> Children{"Has children?"}
    Children -->|Yes| Clip["Clip to bounds<br/>(if clippable)"]
    Clip --> Recurse["Draw children<br/>recursively"]
    Recurse --> Post
    Children -->|No| Post["Post-draw cleanup"]
    Post --> Area["Update visible area<br/>for hit testing"]`

export const SEQUENCE_SOURCE: string = `sequenceDiagram
    autonumber
    participant U as User
    participant WS as grasp-server
    participant Skel as Skeleton pass (LLM)
    U->>WS: prompt
    WS->>Skel: skeleton + contract suffix
    WS->>U: createSurface + root Theme()
    Note over WS,Skel
    WS->>Skel: onSubtreeGeneration ×3`

export const STATE_SOURCE: string = `stateDiagram-v2
    [*] --> Created: RunApplication()
    Created --> Mounted: enter event loop
    Mounted --> Updating: state change / event
    Updating --> Mounted: memo diff + redraw
    Mounted --> Disposed: requestExit()
    Disposed --> [*]`

export const GANTT_SOURCE: string = `gantt
    title Implementation Plan
    dateFormat  YYYY-MM-DD
    section Phase 1 — Widgets
    ArkTSBuild widget           :p1a, 2026-08-11, 5d
    NinjaBuild widget           :p1b, 2026-08-11, 3d
    section Phase 2 — Dep Graph
    arkts.yml parser            :p2a, after p1a, 3d
    DAG generation              :p2b, after p2a, 4d`

export const SEQUENCE_FRAMES_SOURCE: string = `sequenceDiagram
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
    S-->>-U: done`

export const CLASS_SOURCE: string = `classDiagram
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
    class Fish {
        -int sizeInFeet
        -canEat()
    }
    class Zebra {
        +bool is_wild
        +run()
    }
    Animal <|-- Duck
    Animal <|-- Fish
    Animal <|-- Zebra
    Zebra *-- Leg : composition
    Duck ..> Water : depends on`

export const ER_SOURCE: string = `erDiagram
    CUSTOMER {
        string name
        string custNumber
    }
    ORDER {
        int orderNumber
        string deliveryAddress
    }
    LINE-ITEM {
        string productCode
        int quantity
    }
    CUSTOMER ||--o{ ORDER : places
    ORDER ||--|{ LINE-ITEM : contains
    CUSTOMER }o..o{ DELIVERY-ADDRESS : uses`

export const PIE_SOURCE: string = `pie title Pets adopted by volunteers
    "Dogs" : 386
    "Cats" : 85
    "Rats" : 15`

export const DIAGRAM_SOURCES: string[] = [
    FLOWCHART_SOURCE,
    SEQUENCE_SOURCE,
    STATE_SOURCE,
    GANTT_SOURCE,
    SEQUENCE_FRAMES_SOURCE,
    CLASS_SOURCE,
    ER_SOURCE,
    PIE_SOURCE,
]
