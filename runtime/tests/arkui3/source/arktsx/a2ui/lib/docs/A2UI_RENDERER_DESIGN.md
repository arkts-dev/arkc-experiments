# A2UI Renderer Design

## High-Level Overview

The A2UI (ArkTS UI) Renderer is a generative, JSON-driven UI framework designed for runtime component creation and updates. It provides an AI-native architecture optimized for LLM-driven UI generation, combining declarative component definitions with reactive state management and incremental updates.

### Core Architecture

```mermaid
flowchart LR
    subgraph Server["Server / AI Agent"]
        JSON[JSON Commands]
    end

    subgraph Renderer["A2UI Renderer"]
        Parser[Command Parser]
        Exec[Command Executor]
        State[State Store]
        Render[Component Renderer]
        Resolve[Value Resolver]
    end

    subgraph UI["Component Tree"]
        Root[Surface]
        Comp[Components]
    end

    Server -->|"1. Parse"| Parser
    Parser -->|"2. Execute"| Exec
    Exec -->|"3. Mutate"| State
    State -->|"4. Reacts"| Render
    Resolve -->|"5. Resolve bindings"| Render
    Render -->|"6. Display"| UI
    UI -->|"7. Actions"| Server

    style State fill:#ffe1f5
    style Render fill:#e1f5ff
```

### Key Design Principles

| Principle | Description |
|-----------|-------------|
| **Declarative JSON** | UI defined as JSON, parsed and rendered at runtime |
| **State Isolation** | Each surface maintains independent state |
| **Incremental Updates** | Commands mutate state atomically; only affected parts re-render |
| **Reactive Resolution** | Data bindings establish reactive dependencies via `@memo` |
| **Extensibility** | Components, functions, and resolvers are all pluggable |

## State Management Architecture

### State Hierarchy

The renderer organizes state into a three-level hierarchy that enables efficient updates and targeted reactivity:

```mermaid
flowchart TD
    subgraph Level1["Level 1: Application"]
        SM[SurfaceManager State]
    end

    subgraph Level2["Level 2: Surfaces"]
        S1[Surface A]
        S2[Surface B]
        S3[Surface C]
    end

    subgraph Level3["Level 3: Surface State"]
        CMap[Component Tree]
        DVals[Dynamic Values]
        Events[Event Handlers]
    end

    subgraph Stores["Dynamic Value Stores"]
        Str[Strings]
        Num[Numbers]
        Bool[Booleans]
        List[String Lists]
    end

    SM --> S1
    SM --> S2
    SM --> S3

    S1 --> CMap
    S1 --> DVals
    S1 --> Events

    DVals --> Str
    DVals --> Num
    DVals --> Bool
    DVals --> List

    style SM fill:#f3f9ff
    style DVals fill:#fff4e1
    style Stores fill:#e8f5e9
```

### State Mutation Flow

State changes flow through a strict pipeline that ensures consistency and enables reactive updates:

```mermaid
sequenceDiagram
    participant S as Server
    participant P as Parser
    participant E as Executor
    participant ST as State Store
    participant M as @memo System
    participant R as Renderer

    S->>P: JSON Command Batch
    P->>P: Parse to Command[]
    P->>E: Execute(Command[])

    loop For each command
        E->>ST: Mutate state
        Note over ST: Update ComponentMap<br/>Update DynamicValues
        ST->>M: Notify dependency
    end

    M->>M: Track dependencies
    M->>R: Trigger re-render
    R->>R: Render affected components
```

### Incremental Update Algorithm

The core algorithm for incremental updates ensures minimal recomputation:

```mermaid
flowchart TD
    Start[Receive Commands] --> Batch[Group into Batch]
    Batch --> Clone[Shallow Clone State]
    Clone --> Loop{More Commands?}

    Loop -->|Yes| Exec[Execute Command]
    Exec --> Type{Command Type}

    Type -->|Create| Add[Add ComponentDefinition]
    Type -->|Update| Mod[Modify Props/Children]
    Type -->|Delete| Rem[Remove from Map]
    Type -->|SetValue| Set[Update DynamicValue]

    Add --> Track[Track Affected IDs]
    Mod --> Track
    Rem --> Track
    Set --> Track

    Track --> Loop
    Loop -->|No| Commit[Replace State]

    Commit --> Notify{Dependency Check}
    Notify -->|ID changed| ReRender[Re-render Component]
    Notify -->|Value changed| ReResolve[Re-resolve Bindings]
    Notify -->|No change| Skip[Skip]

    ReRender --> Done[Complete]
    ReResolve --> Done
    Skip --> Done

    style Clone fill:#fff3e0
    style Commit fill:#e8f5e9
    style ReRender fill:#e3f2fd
```

**Key Design Decision:** State mutations are batched and applied atomically. The old state remains readable during mutation, then is replaced in a single operation. This ensures:
- No inconsistent intermediate states
- Clear before/after boundaries for reactive system
- Efficient diffing by the `@memo` system

### Component Tree State

The component tree is stored as a flat map indexed by component ID, with parent relationships tracked separately:

```mermaid
graph TD
    subgraph Representation["State Representation"]
        Map[components: Map ID → Definition]
        Parents[parents: Map childID → parentID]
    end

    subgraph Logical["Logical Structure"]
        Root["root"]
        C1["column-1"]
        C2["column-2"]
        B1["button-1"]
        B2["button-2"]
        T1["text-1"]

        Root --> C1
        Root --> C2
        C1 --> B1
        C1 --> B2
        C2 --> T1
    end

    subgraph Mapping["ID Mapping"]
        M1["root → Definition"]
        M2["column-1 → Definition"]
        M3["button-1 → Definition"]
    end

    Representation -.->|Stores| Logical
    Representation -.->|Keys| Mapping

    style Representation fill:#e1f5ff
    style Logical fill:#fff4e1
```

**Why Flat Map?**
- O(1) lookup by ID for any component
- Easy to move components between parents
- No tree traversal for updates
- Natural serialization to JSON

### Dynamic Value State

Dynamic values are type-specialized stores that enable reactive data binding:

```mermaid
flowchart LR
    subgraph Binding[Data Binding]
        B1["/user/name"]
        B2["/counter/value"]
        B3["/settings/enabled"]
    end

    subgraph Stores[Type-Specialized Stores]
        Str[dynamicStrings<br/>Map path → MutableState string]
        Num[dynamicNumbers<br/>Map path → MutableState number]
        Bool[dynamicBooleans<br/>Map path → MutableState boolean]
        List[dynamicStringLists<br/>Map path → MutableState string array]
    end

    subgraph Resolution[Resolution Algorithm]
        Lookup1[Check Strings]
        Lookup2[Check Numbers]
        Lookup3[Check Booleans]
        Lookup4[Check Lists]
        Default[Return Default Value]
    end

    B1 --> Lookup1
    B2 --> Lookup2
    B3 --> Lookup3

    Lookup1 -->|Found| Return[Return Value]
    Lookup1 -->|Not Found| Lookup2
    Lookup2 -->|Found| Return
    Lookup2 -->|Not Found| Lookup3
    Lookup3 -->|Found| Return
    Lookup3 -->|Not Found| Default

    style Stores fill:#e8f5e9
    style Resolution fill:#fff4e1
```

**Reactivity via @memo:**

When a component resolves a dynamic value through `@memo` decorated methods, it establishes a reactive dependency:

```typescript
@memo
resolveDynamicString(value: DynamicString): string | undefined {
    // If value is DataBinding("/user/name")
    // This @memo call subscribes to:
    // dynamicStrings.get("/user/name")
    const stringState = this.dynamicStrings.get(binding.path)
    return stringState?.value
}
```

When the underlying `MutableState` changes, the `@memo` system automatically re-executes any function that accessed it.

## Incrementality System

### The Incrementality Principle

Incrementality in A2UI means that state changes cause only the minimum necessary re-computation and re-rendering. This is achieved through three mechanisms:

1. **Granular State Storage**: Each component and value is independently mutable
2. **Dependency Tracking**: `@memo` tracks exactly what each render accesses
3. **Batched Execution**: Multiple changes are applied together, then re-render once

### Incremental Update Lifecycle

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Receiving: Server sends JSON

    Receiving --> Parsing: Parse to Command[]
    Parsing --> Executing: Begin batch execution

    Executing --> Mutating: Command 1
    Mutating --> Mutating: Command 2
    Mutating --> Mutating: Command N

    Mutating --> Commit: Replace state
    Commit --> Notifying: Notify @memo system

    Notifying --> Diff: Compute affected components
    Diff --> Rendering: Re-render only affected

    Rendering --> Idle: Complete
```

### Affected Component Computation

When state changes, the system determines which components need re-rendering:

```mermaid
flowchart TD
    StateChange[State Change] --> WhatChanged{What Changed?}

    WhatChanged -->|Component Props| PropReRender[Re-render component]
    WhatChanged -->|Component Children| ChildReRender[Re-render parent]
    WhatChanged -->|Component Deleted| ParentReRender[Re-render parent]
    WhatChanged -->|Dynamic Value| ValueReRender[Find dependents]

    ValueReRender --> Lookup[Lookup value dependencies]
    Lookup --> All[Re-render all dependent components]

    PropReRender --> Cascade{Has Children?}
    ChildReRender --> Cascade
    ParentReRender --> Cascade

    Cascade -->|Yes| Recursive[Re-render children recursively]
    Cascade -->|No| Done[Done]

    Recursive --> Done
    All --> Done

    style ValueReRender fill:#fff4e1
    style Done fill:#e8f5e9
```

### Version Prefix Strategy

A critical implementation detail for incrementality is the **version prefix** system:

```
Non-versioned IDs (problematic):
  "main-column" → Re-use same ID, @memo doesn't notice structural change

Versioned IDs (solution):
  "/0/main-column" → Initial render
  "/1/main-column" → After first structural change
  "/2/main-column" → After second structural change
```

**Why this is needed:** When a component's children change (add/remove/reorder), ArkTS's `@memo` may not detect the change if the component's props remain the same. Version prefixes force re-render by changing the lookup path.

```mermaid
flowchart LR
    Original["/0/main-column"] --> Add[Add Child]
    Add --> NewVersion["/1/main-column"]
    NewVersion --> Remove[Remove Child]
    Remove --> NewVersion2["/2/main-column"]

    style Original fill:#e8f5e9
    style NewVersion fill:#fff4e1
    style NewVersion2 fill:#ffe1f5
```

## Command Processing

### Command Types and State Impact

Commands are the atomic operations that transform state. Each command type affects specific state regions:

```mermaid
flowchart TB
    subgraph Commands["Command Types"]
        CC[CreateComponent]
        UC[UpdateComponent]
        DC[DeleteComponent]
        UVS[UpdateStringValue]
        UVN[UpdateNumberValue]
        DVC[DeleteComponent]
    end

    subgraph StateImpact["State Regions Affected"]
        CompMap[components Map]
        Parents[parents Map]
        StrStore[dynamicStrings]
        NumStore[dynamicNumbers]
    end

    CC -->|Adds entry| CompMap
    CC -->|Adds entry| Parents

    UC -->|Updates entry| CompMap

    DC -->|Removes entry| CompMap
    DC -->|Removes entry| Parents

    UVS -->|Updates entry| StrStore
    UVN -->|Updates entry| NumStore

    style Commands fill:#e1f5ff
    style StateImpact fill:#fff4e1
```

### Command Execution Order

Commands within a batch execute sequentially, but effects are applied atomically:

```typescript
// Batch of commands
const commands = [
    new UpdateDynamicNumberValueCommand("/counter", 1),
    new CreateComponentCommand(...),
    new UpdateComponentCommand(...)
]

// Execution model
const oldState = currentState  // Still readable
const newState = oldState.clone()

for (cmd of commands) {
    cmd.execute(newState)  // Mutate clone
}

currentState = newState  // Atomic replacement
// @memo system sees state change, reacts
```

### Parsing and Execution Pipeline

```mermaid
sequenceDiagram
    participant J as JSON
    participant P as Parser
    participant V as Validator
    participant E as Executor
    participant S as State

    J->>P: Raw JSON text
    P->>P: Parse JsonElement
    P->>P: Identify command type

    alt Valid command
        P->>V: Validate structure
        V->>P: Return valid Command
        P->>E: Queue for execution
    else Invalid command
        V->>V: Log error
        V->>P: Skip command
    end

    E->>E: Wait for batch complete
    E->>S: Execute(Command[])
    S->>S: Mutate state atomically
    S->>E: State updated
    E->>J: Acknowledgment
```

## Component Rendering and Reactivity

### Rendering Algorithm

Components render through a recursive dispatch that resolves dynamic values on-demand:

```mermaid
flowchart TD
    Start[Render Component] --> Lookup[Lookup in State]
    Lookup --> Found{Found?}

    Found -->|No| Fallback[Render yellow box]
    Found -->|Yes| Descriptor[Get Descriptor]

    Descriptor --> Parse[Parse props from JSON]
    Parse --> Resolve[Resolve Dynamic Values]

    Resolve --> Memo[Memo Resolution]
    Memo --> Dependency[Establish dependency]

    Dependency --> Render[Execute render function]
    Render --> Children{Has Children?}

    Children -->|Yes| Recurse[Render children recursively]
    Children -->|No| Done[Complete]

    Recurse --> Done

    style Memo fill:#e3f2fd
    style Dependency fill:#fff4e1
```

### Reactive Dependencies

The `@memo` system enables precise dependency tracking:

```mermaid
flowchart LR
    subgraph Render1["Initial Render"]
        R1[Render Component]
        R1 --> V1[Resolve user slash name]
        V1 --> S1["dynamicStrings.get user-name"]
    end

    subgraph Tracking["Dependency Tracking"]
        S1 --> T[Memo tracks dependency]
        T -->|Component depends on| Store["user-name state"]
    end

    subgraph Render2["After Update"]
        U[Update user-name]
        U --> Trigger[Memo detects change]
        Trigger --> R2[Re-render Component]
    end

    style Tracking fill:#ffe1f5
```

### Template-Based List Rendering

Lists use templates with path-based indexing for efficient rendering:

```mermaid
flowchart TD
    subgraph Template["Template Component"]
        TItem[Item Template]
        TItem --> Bind[item dollar dollar slash name]
    end

    subgraph Data["Data Binding"]
        Path[items path]
        Path --> L0[items index 0]
        Path --> L1[items index 1]
        Path --> L2[items index 2]
    end

    subgraph Render["Rendered Output"]
        I1[Item: name = A]
        I2[Item: name = B]
        I3[Item: name = C]
    end

    Path --> Expands[Expands to 3 renders]
    Expands --> I1
    Expands --> I2
    Expands --> I3

    L0 -.->|provides| I1
    L1 -.->|provides| I2
    L2 -.->|provides| I3

    style Template fill:#e1f5ff
    style Render fill:#e8f5e9
```

The special `$$item` path and `$$length` property enable template context:
- `/items/$$length` → Number of items
- `/items/0/$$item/name` → First item's name
- `provideBaseDynamicValuePath("/items/1")` → Context for second item

## Extensibility Model

The renderer extends through three primary extension points:

```mermaid
flowchart TB
    subgraph Extensions["Extension Points"]
        Comp[Components]
        Func[Functions]
        Res[Resolvers]
    end

    subgraph Registration["Registration"]
        CR[ComponentRegistry]
        FM[FunctionMap]
        RM[ResolverChain]
    end

    subgraph Usage["Usage in JSON/Rendering"]
        J1[component MyType]
        J2[call myFunc]
        J3[bind myPath]
    end

    Comp --> CR
    Func --> FM
    Res --> RM

    J1 --> CR
    J2 --> FM
    J3 --> RM

    style Extensions fill:#e1f5ff
```

### Component Registration Pattern

Components follow a consistent registration pattern:

1. **Options Class**: Extends `ComponentCommonOptions`, adds typed properties
2. **Parser**: Static `fromJSON` converts JSON to options
3. **Render Function**: `@memo` decorated, resolves dynamic values
4. **Descriptor**: Bundles name, children mode, render, parser

### Function Extension Pattern

Local functions extend value resolution:

1. **Implement Interface**: Define `name()` and `call()` methods
2. **Register**: Add to surface's `builtinFunctions` map
3. **Use**: Reference in JSON via `{ "call": "name", "args": [...] }`

## Performance Characteristics

### Incrementality Benefits

| Operation | Cost | Notes |
|-----------|------|-------|
| Update single value | O(dependents) | Only re-renders affected components |
| Update component props | O(subtree) | Component + descendants |
| Create component | O(1) + render | Map insert + render |
| Delete component | O(1) + parent | Map delete + parent re-render |

### Memory Characteristics

- **Component Storage**: O(N) where N = number of components
- **Dependency Tracking**: O(D) where D = number of dynamic value accesses
- **Version Prefix**: O(V) where V = number of structural changes (can be cleaned up)

### Optimization Strategies

1. **Batch Updates**: Group multiple commands into single batch
2. **Type-Specialized Stores**: Separate maps avoid type checking
3. **Flat Component Map**: O(1) lookup vs tree traversal
4. **Lazy Resolution**: Values resolved only when accessed during render

## Summary

The A2UI Renderer achieves efficient generative UI through:

1. **Hierarchical State**: Application → Surface → Component/Value isolation
2. **Atomic Mutations**: Batched commands with consistent state replacement
3. **Reactive Resolution**: `@memo` tracks dependencies automatically
4. **Incremental Updates**: Only affected components re-render
5. **Version Prefixes**: Force re-renders on structural changes
6. **Type-Specialized Stores**: Efficient value lookup and update

The design prioritizes predictability (state changes are atomic), performance (minimal re-rendering), and extensibility (pluggable components, functions, resolvers).
