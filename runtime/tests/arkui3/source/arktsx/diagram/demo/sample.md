# Sample Markdown with Mermaid

This file demonstrates opening a Markdown document and rendering its Mermaid blocks.

## Data flow

```mermaid
flowchart LR
    A[User Code<br/>.ets] --> B[arkts<br/>Compiler]
    B --> C[.abc Bytecode]
    C --> D[Ark VM<br/>Runtime]
    D --> E[Component<br/>Tree]
    E --> F[Memo<br/>Diffing]
```

## Event loop

```mermaid
flowchart LR
    Start["Loop Start"] --> Timers["processTimers()<br/>fire expired timers"]
    Timers --> Register["hub.registerSleeping(waiter)"]
    Register --> Wait["waiter.wait(nextTimeout)"]
    Wait --> Schedule["Coroutine.Schedule()"]
    Schedule --> Check{"Timers fired?<br/>External I/O?"}
    Check -->|No| Start
```

## A sequence

```mermaid
sequenceDiagram
    participant U as User
    participant S as Server
    U->>S: request
    S-->>U: response
```
