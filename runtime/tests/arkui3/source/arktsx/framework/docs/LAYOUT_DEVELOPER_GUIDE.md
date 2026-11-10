# Layout System Developer Guide

A concise guide for using and extending the Koala ArkTS layout system.

## Quick Start

### Key Concepts

| Concept | Description |
|---------|-------------|
| **Constraints** | Size boundaries passed from parent to child (min/max) |
| **SizePolicy** | How components respond: `Wrapped`, `Stretched`, `Fixed` |
| **Two-Phase Algorithm** | Measure (calculate sizes) → Layout (position elements) |
| **Alignment** | Position children within available space |

### Decision Tree: Which SizePolicy?

```
Need component size?
├─ Shrink to fit content? → SizePolicy.Wrapped
├─ Fill available space? → SizePolicy.Stretched
└─ Fixed size? → SizePolicy.Fixed (set width/height in style)
```

## Common Layout Patterns

### Center Content

```typescript
Container({
    widthPolicy: SizePolicy.Stretched,
    heightPolicy: SizePolicy.Stretched,
    alignment: Alignment.Center
}) {
    Text("Centered")
}
```

### Horizontal Row

```typescript
Row({
    widthPolicy: SizePolicy.Stretched,
    contentGap: 12
}) {
    Button("Cancel")
    Button("OK")
}
```

### Header-Content-Footer

```typescript
Column({
    widthPolicy: SizePolicy.Stretched,
    heightPolicy: SizePolicy.Stretched,
    contentGap: 0
}) {
    // Header: Fixed height
    Container({ height: 60, widthPolicy: SizePolicy.Stretched }) {
        Text("Header")
    }
    // Content: Fills remaining space
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched
    }) {
        // Main content
    }
    // Footer: Fixed height
    Container({ height: 40, widthPolicy: SizePolicy.Stretched }) {
        Text("Footer")
    }
}
```

### Scrollable List

```typescript
ScrollableColumn({
    widthPolicy: SizePolicy.Stretched,
    heightPolicy: SizePolicy.Stretched
}) {
    for (const item of items) {
        ListItem(item)
    }
}
```

## Dos and Don'ts

### DO ✅

- **Use `gap` for spacing** between siblings
- **Use `padding` for spacing** inside containers
- **Use `Wrapped`** for content-sized components (Text, Image)
- **Use `Stretched`** for containers that should fill space
- **Reuse constraint objects** when measuring multiple children
- **Check `geometryDirty` flag** before re-measuring
- **Use `Start`/`End`** for RTL-aware layouts instead of `Left`/`Right`

### DON'T ❌

- **Don't use margins** - not supported, use gaps/padding instead
- **Don't set fixed constraints** unless necessary - prefer bounded constraints
- **Don't double-measure** unnecessarily - causes exponential complexity
- **Don't create new Constraint objects** in loops - reuse them
- **Don't modify constraints** during measurement
- **Don't nest Wrapped containers** deeply - causes layout thrashing

## Tips and Tricks

### Performance

```typescript
// ❌ BAD: Creates new constraints each iteration
for (const child of children) {
    const cc = Constraints.someThatFitsWithOffset(c, px, py)
    child.layout.measure(child, cc)
}

// ✅ GOOD: Reuses constraint object
const childConstraints = Constraints.someThatFitsWithOffset(c, px, py)
for (const child of children) {
    child.layout.measure(child, childConstraints)
}
```

### Avoiding Double Measure

```typescript
// FlowLayout separates stretched/non-stretched children
// to measure them only once each
const stretched: ComponentNode[] = []
const nonStretched: ComponentNode[] = []

for (const child of children) {
    if (child.style.widthPolicy === SizePolicy.Stretched) {
        stretched.push(child)
    } else {
        nonStretched.push(child)
    }
}
// Measure each group only once
```

### RTL-Safe Layouts

```typescript
// ❌ BAD: Not RTL-aware
style.horizontalAlignment = HorizontalAlignment.Left

// ✅ GOOD: RTL-aware
style.horizontalAlignment = HorizontalAlignment.Start
```

### Percentage Sizing

```typescript
// 50% width, 100% height
Container({
    widthPolicy: SizePolicy.Stretched,
    widthPercent: 50,
    heightPolicy: SizePolicy.Stretched,
    heightPercent: 100
})
```

## Implementing Custom Layouts

### Template

```typescript
import { Layout, ComponentNode, Constraints } from "./layout"
import { SizePolicy } from "./policy"
import { setNodeSize, setNodePosition } from "./utils"
import { Indents } from "./style"

export class MyLayout implements Layout {
    measure(node: ComponentNode, constraints: Constraints): void {
        const padding = node.style.padding ?? Indents.Zero
        const children = node.components

        // 1. Determine initial size from constraints
        let width = getWidthForConstraints(node, constraints)
        let height = getHeightForConstraints(node, constraints)

        // 2. Create child constraints with padding offset
        const childConstraints = Constraints.someThatFitsWithOffset(
            constraints,
            padding.amountByX,
            padding.amountByY
        )

        // 3. Measure children and adjust size
        for (const child of children) {
            if (child.style.visible) {
                child.layout.measure(child, childConstraints)
                // Update width/height based on children...
            }
        }

        // 4. Set final size, then record the offer — `measureChild` change
        // detection on the next pass reads `lastConstraints`, so omitting this
        // re-measures the node every frame.
        setNodeSize(node, width, height)
        node.recordLastConstraints(constraints)
    }

    layout(node: ComponentNode, x: number, y: number): void {
        setNodePosition(node, x, y)

        // Position children based on layout algorithm
        const padding = node.style.padding ?? Indents.Zero
        let childX = x + padding.start
        let childY = y + padding.top

        for (const child of node.components) {
            if (child.style.visible) {
                child.layout.layout(child, childX, childY)
                // Update childX, childY for next child...
            }
        }
    }
}
```

### Using in Component

```typescript
@memo
export function MyContainer(style: Style, content: () => void): void {
    Component(ThemeStyle("MyContainer"), () => {
        UseComponentInfo({ name: "MyContainer" })
        UseLayout(new MyLayout())
        UseStyle(style)
        content()
    })
}
```

## Constraint Factory Reference

| Method | Use Case |
|--------|----------|
| `Constraints.someThatFitsWithOffset(parent, x, y)` | Bounded by parent with padding |
| `Constraints.withOffset(parent, x, y)` | Exact parent size with offset |
| `Constraints.bounds(minW, maxW, minH, maxH, parent?)` | Explicit bounds |
| `Constraints.bounds(w, h, parent?)` | Explicit bounds, zero as the minimum |
| `Constraints.fixed(w, h, parent?)` | Fixed dimensions |
| `Constraints.withBounds(maxW, maxH, padding?)` | Instance method: the bounds a container offers a child inside its padding |

## Alignment Reference

| Horizontal | Vertical | Combined | RTL-Safe |
|------------|----------|----------|----------|
| Left | Top | `LeftTop` | ❌ |
| Center | Center | `Center` | - |
| Right | Bottom | `RightBottom` | ❌ |
| Start | - | `StartTop` | ✅ |
| End | - | `EndBottom` | ✅ |

## Troubleshooting

| Issue | Cause | Fix |
|-------|-------|-----|
| Component too large | Wrong SizePolicy | Use `Wrapped` for content |
| Component not expanding | Wrong SizePolicy | Use `Stretched` to fill |
| Layout slow | Double measure | Cache child sizes |
| Text not wrapping | Stretched policy | Use `Wrapped` |
| RTL broken | Absolute alignment | Use `Start`/`End` |

## Source Code Reference

### Core Layout Files

| Component | File | Line |
|-----------|------|------|
| `Constraints` | [constraints.ets](../lib/layout/constraints.ets) | 75 |
| `SizePolicy` | [policy.ets](../lib/layout/policy.ets) | 16 |
| `Layout` interface | [layout.ets](../lib/layout/layout.ets) | 31 |
| `BoxLayout` | [layout.ets](../lib/layout/layout.ets) | 37 |
| `FlowLayoutImpl` | [flow.ets](../lib/layout/flow.ets) | 181 |
| `Scrollable` | [scrollable.ets](../lib/layout/scrollable.ets) | 88 |
| `ScrollAdapter` | [scrollAdapter.ets](../lib/layout/scrollAdapter.ets) | 205 |
| `Alignment` | [alignment.ets](../lib/layout/alignment.ets) | 20 |
| `TextLayout` | [text.ets](../lib/components/text.ets) | 723 |
| `ImageLayout` | [layout.ets](../lib/layout/layout.ets) | 138 |

### Utility Functions

| Function | File | Line |
|----------|------|------|
| `setNodeSize` | [utils.ets](../lib/layout/utils.ets) | 89 |
| `setNodePosition` | [utils.ets](../lib/layout/utils.ets) | 97 |
| `getWidthForConstraints` | [utils.ets](../lib/layout/utils.ets) | 105 |
| `getHeightForConstraints` | [utils.ets](../lib/layout/utils.ets) | 132 |

## Related Documentation

- [Layout Engine Design](LAYOUT_ENGINE_DESIGN.md) - Architecture and algorithm details