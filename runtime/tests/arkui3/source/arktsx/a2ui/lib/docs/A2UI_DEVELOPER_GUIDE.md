# A2UI Developer Guide

A concise guide for using and extending the A2UI generative UI framework.

## Quick Start

### Key Concepts

| Concept | Description |
|---------|-------------|
| **Surface** | Independent container for dynamic UI content |
| **Component** | JSON-driven UI element with typed properties |
| **Command** | Atomic operation (Create/Update/Delete) |
| **Dynamic Value** | Resolvable value (literal, binding, or function) |
| **Server Action** | Event sent from client to server |

### Decision Tree: Dynamic Value Type

```
Need to pass a value?
├─ Static text/number? → Use literal value
├─ Reference server state? → DataBinding: `{ "bind": "/path" }`
└─ Need computation? → FunctionCall: `{ "call": "funcName", "args": [...] }`
```

## Embedding A2UI in ArkUI3 Application

### Complete Integration Example

```typescript
import { memo } from 'arkui.incremental.runtime.annotations'
import { SurfaceRoot, Surface, SurfaceManager, ServerAction } from "arktsx.a2ui"
import { Column, Text } from "arktsx.ui"

// 1. Define server action handler
function handleServerAction(
    surfaceId: string,
    action: ServerAction,
    manager: SurfaceManager
): void {
    console.log(`[A2UI] Action: ${action.name} on surface "${surfaceId}"`)

    // Handle specific actions
    switch (action.name) {
        case "buttonClick":
            const buttonId = action.args.get("buttonId")
            console.log(`Button ${buttonId} clicked`)
            // Process action, update UI, send to server, etc.
            break
        case "submitForm":
            const formData = action.args.get("data")
            console.log(`Form submitted: ${formData}`)
            break
        default:
            console.log(`Unknown action: ${action.name}`)
    }

    // Example: Send action back to server via WebSocket
    // serverConnection.sendAction(surfaceId, action)
}

// 2. Create main app component
@memo
export function MyA2UIApp(): void {
    SurfaceRoot(
        handleServerAction,
        () => {
            Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
                // Static UI
                Text({ text: "A2UI Demo", variant: "h1" })

                // Dynamic surface - will be populated by JSON commands
                Surface("main-ui")
            }
        }
    )
}

// 3. Application entry point
export function main(): void {
    RunApplication(MyA2UIApp, {
        appTitle: "A2UI Demo Application",
        frameWidth: 1200,
        frameHeight: 800
    })
}
```

**Note:** Built-in components (Button, Text, Row, etc.) are registered automatically by `SurfaceRoot`. Custom components can be registered via `SurfaceManager.customComponents` (see "Implementing Custom Components" below).

### Sending Commands to Surface

Commands are typically sent via a stream reader connected to the surface manager:

```typescript
import { connectReaderToSurfaceManager, currentSurfaceManager } from "arktsx.a2ui"
import { Reader, JsonAccumulatingReader } from "arktsx.io"

// Method 1: Connect a stream of JSON elements to the surface manager
// This is the recommended way for server-sourced UI updates
function connectJsonStream(jsonReader: Reader<jsonx.JsonElement>): void {
    connectReaderToSurfaceManager(jsonReader)
}

// Method 2: Get the SurfaceManager and send parsed commands directly
import { A2UIParser } from "arktsx.a2ui"

function sendJsonCommands(jsonText: string): void {
    const parser = new A2UIParser()
    const commands = parser.parse(jsonText)  // Parse JSON to commands
    const manager = currentSurfaceManager()
    manager.updateWithCommands(commands)
}

// Method 3: Send commands in response to server actions
// Handle actions and send new commands back to the server
function handleServerAction(
    surfaceId: string,
    action: ServerAction,
    manager: SurfaceManager
): void {
    // Process the action...
    // Send updated commands (typically from LLM response)
    const response = await llmClient.sendMessage(prompt)
    const commands = new A2UIParser().processStream(response)
    manager.updateWithCommands(commands)
}
```

### WebSocket Integration

```typescript
import { WebSocketSurfaceConnection } from "arktsx.a2ui"

@memo
export function ConnectedA2UIApp(): void {
    // Establish WebSocket connection to A2UI server
    let connection = rememberDisposable(
        () => new WebSocketSurfaceConnection("ws://localhost:8080/a2ui"),
        (conn) => conn?.dispose()
    )

    SurfaceRoot(
        (surfaceId, action, manager) => {
            // Send actions back to server
            connection.sendAction(surfaceId, action)
        },
        () => {
            Surface("remote-ui")
        }
    )
}
```

## Common Patterns

### Row with Buttons

```json
{
    "component": "Row",
    "id": "button-row",
    "gap": 12,
    "children": [
        {
            "component": "Button",
            "id": "cancel-btn",
            "variant": "secondary",
            "action": { "name": "cancel" },
            "children": [{
                "component": "Text",
                "id": "cancel-label",
                "text": "Cancel"
            }]
        },
        {
            "component": "Button",
            "id": "confirm-btn",
            "variant": "primary",
            "action": { "name": "confirm" },
            "children": [{
                "component": "Text",
                "id": "confirm-label",
                "text": "Confirm"
            }]
        }
    ]
}
```

### List with Template

```json
{
    "component": "List",
    "id": "items-list",
    "children": [{
        "templateId": "item-template",
        "path": "/items"
    }]
}

// Template defined separately
{
    "component": "Text",
    "id": "item-template",
    "text": { "bind": "/$$item/name" }
}
```

### Dynamic Text Update

```json
// Initial
{
    "component": "Text",
    "id": "status",
    "text": "Loading..."
}

// Streaming update
{
    "updateDynamic": {
        "path": "/status/text",
        "value": "Complete!"
    }
}
```

## Dos and Don'ts

### DO ✅

- **Use `@memo`** on all component render functions
- **Extend `ComponentCommonOptions`** for custom components
- **Implement `fromJSON`** for JSON parsing
- **Resolve dynamic values** through `currentDynamicValueResolver()`
- **Use `renderChildren`** instead of direct child rendering
- **Group commands** into batches for efficiency

### DON'T ❌

- **Don't cache resolved values** across renders (breaks reactivity)
- **Don't modify `props`** directly (they're shared)
- **Don't use hardcoded IDs** (risk collisions)
- **Don't forget to register** custom components
- **Don't use `rawJson`** for standard properties

## Tips and Tricks

### Efficient List Rendering

```typescript
// ✅ GOOD: Uses RepeatByArray
@memo
export function MyList(options: ListOptions): void {
    const items = resolver.resolveDynamicStringList(options.items) ?? []
    RepeatByArray<string>(
        items,
        (item, index) => toCallsiteID(`${options.id}-${index}`),
        (item, index) => {
            ListItem({ text: item })
        }
    )
}
```

### Safe Value Resolution

```typescript
// ✅ GOOD: Always provide fallback
const name = resolver.resolveDynamicString(options.name) ?? "Unknown"
const count = resolver.resolveDynamicNumber(options.count) ?? 0
```

### Action with Arguments

```json
{
    "action": {
        "name": "selectItem",
        "args": {
            "itemId": { "bind": "/$$item/id" }
        }
    }
}
```

### Conditional Rendering

```typescript
// Use formatString with not for conditional display
Text({
    "text": {
        "call": "formatString",
        "args": [
            "{} items",
            {
                "call": "and",
                "args": [
                    { "bind": "/visible" },
                    { "bind": "/count" }
                ]
            }
        ]
    }
})
```

## Implementing Custom Components

### Template

```typescript
import { memo } from 'arkui.incremental.runtime.annotations'
import { ComponentCommonOptions, DynamicParser, CustomComponentDescriptor, CustomChildrenMode } from "arktsx.a2ui"
import { Container, Text } from "arktsx.ui"

// 1. Define options class
export class ProfileCardOptions extends ComponentCommonOptions {
    name: DynamicString
    role: DynamicString

    constructor(id: string, name: DynamicString, role: DynamicString) {
        super(id)
        this.name = name
        this.role = role
    }

    static fromJSON(json: jsonx.JsonElement): ProfileCardOptions | undefined {
        const common = ComponentCommonOptions.fromJSON(json)
        if (!common) return undefined

        const name = DynamicParser.parseDynamicString(json.tryGetElement("name"))
        if (!name) return undefined

        const role = DynamicParser.parseDynamicString(json.tryGetElement("role"))
        if (!role) return undefined

        const options = new ProfileCardOptions(common.id, name, role)
        options.accessibility = common.accessibility
        return options
    }
}

// 2. Implement render function
@memo
export function ProfileCard(options: ProfileCardOptions): void {
    const resolver = currentDynamicValueResolver()
    const name = resolver.resolveDynamicString(options.name) ?? ""
    const role = resolver.resolveDynamicString(options.role) ?? ""

    Container({ padding: 16, cornerRadius: 8 }) {
        Text({ text: name, variant: "h3" })
        Text({ text: role, variant: "body" })
    }
}

// 3. Register component
export function registerProfileCard(registry: CustomComponentRegistry): void {
    registry.register(new CustomComponentDescriptor(
        "ProfileCard",
        CustomChildrenMode.None,
        @memo (props: ComponentCommonOptions): void => {
            ProfileCard(props as ProfileCardOptions)
        },
        ProfileCardOptions.fromJSON
    ))
}
```

### Using Custom Component

```typescript
import { memo, RunEffect } from 'arkui.incremental.runtime'
import { SurfaceRoot, currentSurfaceManager } from "arktsx.a2ui"

// Register custom components when surface manager is available
@memo
export function MyA2UIApp(): void {
    const manager = currentSurfaceManager()

    RunEffect(manager, (mgr: SurfaceManager) => {
        // Register custom components
        registerProfileCard(mgr.customComponents)
    })

    SurfaceRoot(
        handleServerAction,
        () => {
            // Your UI here
            Surface("main-ui")
        }
    )
}
```

### JSON Usage

```json
{
    "component": "ProfileCard",
    "id": "user-card",
    "name": "Jane Developer",
    "role": "Senior Engineer"
}
```

## Command Reference

### Create Component

```json
{
    "createComponent": {
        "parent": "parent-id",
        "component": {
            "component": "Button",
            "id": "my-btn",
            "variant": "primary"
        }
    }
}
```

### Update Component

```json
{
    "updateComponent": {
        "id": "my-btn",
        "props": {
            "variant": "secondary"
        }
    }
}
```

### Update Dynamic Value

```json
{
    "updateDynamic": {
        "path": "/counter/value",
        "value": 42
    }
}
```

### Delete Component

```json
{
    "deleteComponent": {
        "id": "my-btn"
    }
}
```

## Dynamic Value Reference

### Data Binding Paths

| Path | Resolves To |
|------|-------------|
| `/user/name` | String from `dynamicStrings` |
| `/counter/value` | Number from `dynamicNumbers` |
| `/settings/enabled` | Boolean from `dynamicBooleans` |
| `/items/3` | 4th element from `dynamicStringLists` |

### Function Calls

| Function | Args | Result |
|----------|------|--------|
| `formatString` | template + values | Formatted string |
| `not` | boolean | Logical negation |
| `and` | boolean... | Logical AND |
| `or` | boolean... | Logical OR |
| `increment` | number | Incremented value |

## Built-in Components

| Component | Key Props | Children Mode |
|-----------|-----------|---------------|
| `Button` | variant, action | OnlyFirst |
| `Text` | text, variant | None |
| `Image` | url, fit | None |
| `Row` | gap, alignment | AllowTemplate |
| `Column` | gap, alignment | AllowTemplate |
| `List` | items | AllowTemplate |
| `Card` | elevation | OnlyFirst |
| `TextField` | hint, value | None |
| `CheckBox` | checked | None |

## Source Code Reference

### Core Files

| Component | File | Description |
|-----------|------|-------------|
| `SurfaceManager` | [surfaceManager.ets](../surfaceManager.ets) | Manages multiple surfaces |
| `SurfaceState` | [state.ets](../state.ets) | Per-surface state and resolver |
| `renderComponent` | [renderer.ets](../renderer.ets) | Registry-based rendering |
| `Command` classes | [state.ets](../state.ets) | Create/Update/Delete commands |
| `ComponentRegistry` | [types.ets](../types.ets) | Component registration |

### Component Files

| Component | File |
|-----------|------|
| Button | [button.ets](../button.ets) |
| Text | [text.ets](../text.ets) |
| Image | [image.ets](../image.ets) |
| Row/Column | [row.ets](../row.ets), [column.ets](../column.ets) |
| List | [list.ets](../list.ets) |
| Card | [card.ets](../card.ets) |
| TextField | [textfield.ets](../textfield.ets) |

## Troubleshooting

| Issue | Cause | Fix |
|-------|-------|-----|
| Component not visible | Not registered | Call `registry.register()` |
| Value not updating | Wrong store type | Match path to store |
| Action not firing | Missing handler | Set handler in `SurfaceRoot` |
| List not rendering | Missing template | Define template component |

## Related Documentation

- [A2UI Renderer Design](A2UI_RENDERER_DESIGN.md) - Architecture details
