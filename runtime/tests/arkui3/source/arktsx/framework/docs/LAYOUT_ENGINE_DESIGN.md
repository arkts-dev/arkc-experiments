# Layout Engine Design

## High-Level Overview

The Koala ArkTS framework implements a constraint-based layout engine inspired by modern UI frameworks such as Flutter and Jetpack Compose. The layout system operates on a two-phase algorithm: measure and layout. This design enables efficient computation of component sizes and positions while supporting complex layout scenarios including flexbox-like behaviors and scrollable content.

### Core Architecture

The layout engine centers around three key abstractions working together. Constraints represent size boundaries passed from parent to child components, defining the allowable size ranges for layout calculations. Layout provides algorithm implementations that execute the measure and layout phases to determine component sizes and positions. SizePolicy defines how components respond to constraints, specifying whether they should wrap to content, stretch to fill space, or maintain fixed dimensions. The measurement process flows top-down from the window or root container through the component tree, with each node determining its size based on constraints received from its parent and measuring its children with appropriately restricted constraints.

```mermaid
flowchart TB
    subgraph UI["UI Tree"]
        Root[Root Component]
        Container1[Container]
        Container2[Container]
        Text1[Text: Hello]
        Text2[Text: World]
        Button[Button]

        Root --> Container1
        Root --> Container2
        Container1 --> Text1
        Container1 --> Text2
        Container2 --> Button
    end

    subgraph Layout["Layout Engine"]
        Constraints[Constraints]
        Measure[Measure Phase]
        LayoutPhase[Layout Phase]
        SizePolicy[SizePolicy]
        Size[Size spec.]
    end

    subgraph Render["Rendering"]
        Painter[Painter]
        GPU[GPU / Screen]
        Screen[Screen Display]
    end

    UI -->|"Component Tree + Styles"| Layout
    Constraints -->|"Constraints flow down"| Measure
    Size -->|"Style Applied"| Measure
    SizePolicy -->|"Style Applied"| Measure
    Measure -->|"Sizes flow up"| LayoutPhase
    Layout -->|"Positions (x, y)"| Render
    Painter -->|"Draw calls"| GPU
    GPU -->|"Displayed content"| Screen

    style Layout fill:#e1f5ff
    style Render fill:#fff4e1
```

## Design Principles

### Basic Algorithm

The layout algorithm follows a structured four-phase process. First, the parent container provides size constraints (minimum and maximum dimensions) to its measurable children. These child constraints are defined exclusively by the layout algorithm of the parent, and parent containers must call measure on each child. Second, child constraints are further restricted by node style properties, such as setting fixed sizes or applying paddings, before being passed to the current node. Third, the current node selects suitable constraints for its children, calls measure on them, gathers the returned sizes, and determines its own size based on the passed constraints. Finally, the returned size is decorated with paddings and other properties from style, the node box size is updated, and then the size returns to the parent.

```mermaid
flowchart TD
    Start[Layout Triggered] --> Measure[Measure Phase]
    Measure --> M1[Parent receives constraints]
    M1 --> M2[Parent calculates child constraints]
    M2 --> M3[Parent measures each child]
    M3 --> M4{More children?}
    M4 -->|Yes| M3
    M4 -->|No| M5[Parent determines own size]
    M5 --> M6[Return size to parent]

    M6 --> Layout[Layout Phase]
    Layout --> L1[Parent positioned at x, y]
    L1 --> L2[Parent positions each child]
    L2 --> L3{More children?}
    L3 -->|Yes| L2
    L3 -->|No| L4[Layout complete]

    L4 --> Render[Ready for painting]

    style Measure fill:#e3f2fd
    style Layout fill:#fff3e0
    style Render fill:#e8f5e9
```


### Layout Data Flow

```mermaid
sequenceDiagram
    participant App as Application
    participant Tree as UI Tree
    participant Layout as Layout Engine
    participant Painter as Painter
    participant Screen as Screen

    Note over Tree,Screen: Initial Layout Pass

    App->>Tree: Update UI (state change, new component)
    Tree->>Layout: Trigger layout recomputation

    Note over Layout: MEASURE PHASE
    Layout->>Layout: measure(root, windowConstraints)
    Layout->>Layout: measure(child1, childConstraints)
    Layout->>Layout: measure(child2, childConstraints)
    Layout-->>Tree: Component sizes determined

    Note over Layout: LAYOUT PHASE
    Layout->>Layout: layout(root, 0, 0)
    Layout->>Layout: layout(child1, x, y)
    Layout->>Layout: layout(child2, x, y)
    Layout-->>Tree: All positions set

    Tree->>Painter: Render tree with sizes & positions
    Painter->>Screen: Draw to display
    Screen-->>App: Visual update complete
```


### Performance Considerations

The layout system incorporates several performance optimizations. Sizes are not allocated explicitly to avoid allocator pressure with small short-living objects. Instead, size values are passed and returned as primitive number types, reducing memory allocation overhead. Double measure is possible but should be avoided where possible, as it leads to exponential complexity of the measuring algorithm. Despite this, double measure is not forbidden, since clients require flexbox- and grid-like layouts which may perform double-measure for proper sizing. Additionally, using MeasurePolicy helps avoid redundant type checks and improves overall performance.

### Design Guidelines

The framework provides specific guidelines for optimal layout implementation. Layouts should restrict child constraints as little as possible. There is no need to set fixed size for a child if it is possible to set max size and the container can adapt to smaller sizes. In general, fixed sizes should be used only as current component constraints if fixed size is defined in style. Another important guideline is that margins are not supported in the system. Developers should use gaps and paddings for spacing instead, as margins are heavy for runtime and implementation due to margin collapse complexity.

## Core Components

### Constraints

The `Constraints` class defines size boundaries for layout:

```typescript
export class Constraints {
    public readonly minWidth: number
    public readonly maxWidth: number
    public readonly minHeight: number
    public readonly maxHeight: number
    public readonly closestParentMaxWidth: number
    public readonly closestParentMaxHeight: number
}
```

The four bounds are plain numbers: a fixed size has min equal to max, a bounded range has min differing from max, and `Infinity` as a max means an unrestricted axis, typically used for scrollable areas. The two `closestParentMax*` fields are resolved at construction and hold the closest bounded ancestor's finite max minus the offsets accumulated along unbounded links, which is what `SizePolicy.Stretched` resolves against when its own axis is unbounded. They are `Infinity` when no bounded ancestor exists. There is no separate `Constraint` type and no preference enum — the range itself carries the meaning.

#### Factory Methods

The class constructs its instances, so these statics are the entry points. `Constraints.someThatFitsWithOffset(parent, widthOffset, heightOffset)` restricts the size to fit within the parent size while accounting for offsets. `Constraints.withOffset(parent, widthOffset, heightOffset)` provides the exact parent size with offset adjustments, primarily used for `SizePolicy.Stretched`. `Constraints.bounds(minWidth, maxWidth, minHeight, maxHeight, parent?)` takes explicit bounds, and the two-argument `Constraints.bounds(width, height, parent?)` is the same restricted to zero as the minimum. `Constraints.fixed(width, height, parent?)` creates an exact fixed size, with min equal to max on both axes.

#### Combinators

Instance methods derive a new `Constraints` from an existing one. `withWidthBounds(minWidth, maxWidth)` and `withHeightBounds(minHeight, maxHeight)` replace one axis and keep the other, `withFixedWidth(size)` and `withFixedHeight(size)` are those with min equal to max, and `clampWidth(size)` / `clampHeight(size)` clamp a number into the range of one axis. The `with*` methods return the existing instance when the new bounds are the same, so a container that offers unchanged bounds across measure passes keeps one reference instead of allocating an equal object each time.

`withBounds(maxWidth, maxHeight, padding?)` is the one a container uses to offer bounds to a child inside its padding. A finite bound is imposed exactly: it becomes the minimum as well as the maximum, and it serves as the resolved closest-parent bound, so a stretched descendant resolves against it. An infinite bound leaves the axis free but still narrows the inherited closest-parent bound by the padding.

#### Constraint Propagation

```mermaid
flowchart LR
    subgraph Level1["Level 1: Root/Window"]
        W1[Window<br/>1000×800]
    end

    subgraph Level2["Level 2: Containers"]
        C1[Container Stretched<br/>constraints: 0-1000 × 0-800<br/>size: 1000×600]
        C2[Container Wrapped<br/>constraints: 0-1000 × 0-800<br/>size: 200×100]
    end

    subgraph Level3["Level 3: Children"]
        T1[Text Wrapped<br/>constraints: 0-980 × 0-580<br/>size: 50×30]
        T2[Text Wrapped<br/>constraints: 0-980 × 0-580<br/>size: 60×30]
        B1[Button Fixed<br/>constraints: 100-100 × 40-40<br/>size: 100×40]
    end

    W1 -->|"constraints ↓"| C1
    W1 -->|"constraints ↓"| C2
    C1 -->|"constraints ↓"| T1
    C1 -->|"constraints ↓"| T2
    C2 -->|"constraints ↓"| B1

    T1 -->|"size ↑"| C1
    T2 -->|"size ↑"| C1
    B1 -->|"size ↑"| C2
    C1 -->|"size ↑"| W1
    C2 -->|"size ↑"| W1

    style W1 fill:#f3f9ff
    style C1 fill:#e8f4fd
    style C2 fill:#e8f4fd
    style T1 fill:#fff9e6
    style T2 fill:#fff9e6
    style B1 fill:#fff9e6
```

### SizePolicy and Constraints Relation

The `SizePolicy` enum defines how components respond to constraints through three distinct policies. SizePolicy.Wrapped calculates the size by clamping the content size between minimum and maximum bounds, causing the component to shrink to fit its content. This policy serves as the default for Text, Image, and other content-driven components. SizePolicy.Stretched sets the size to the maximum constraint value, with special handling for infinite constraints where it falls back to content size for containers or intrinsic size for Images and Texts, or an implementation-defined size. This policy is used for components that should fill available space and supports percentage-based sizing via widthPercent and heightPercent properties. SizePolicy.Fixed uses the size value directly from the style, requiring that constraints must have minSize equal to maxSize equal to the style-defined size.

### Layout Interface

The `Layout` interface defines the contract that all layout implementations must follow. The interface requires two methods: measure and layout. The measure method determines component size based on the provided constraints, calculating the appropriate dimensions for the component and its children. The layout method positions the component at the specified coordinates and handles positioning of its children relative to the parent.

```typescript
export interface Layout {
    measure(node: ComponentNode, constraints: Constraints): void
    layout(node: ComponentNode, x: number, y: number): void
}
```

## Standard Layout Implementations

### BoxLayout

The `BoxLayout` serves as the base container layout implementation. This layout places content in a stack, with children positioned one on top of another. The size is determined by the maximum dimensions of its content when using the Wrapped sizing policy. When a child size is smaller than the box size, alignment properties are applied from either the box or the child style to position the child appropriately within the available space.

**Measure Phase**:
```typescript
protected measureChildren(
    node: ComponentNode,
    constraints: Constraints,
    children: readonly ComponentNode[],
    width: number,
    height: number
): void {
    const style = node.style
    const padding = style.padding
    const widthWrapped = style.widthPolicy === SizePolicy.Wrapped
    const heightWrapped = style.heightPolicy === SizePolicy.Wrapped
    let childConstraints = Constraints.someThatFitsWithOffset(
        constraints,
        padding.amountByX,
        padding.amountByY
    )

    // If not wrapped, fix the child constraint size. Constraints are immutable,
    // so each call returns a new object rather than mutating one in place.
    if (!widthWrapped) {
        childConstraints = childConstraints.withFixedWidth(width - padding.amountByX)
    }
    if (!heightWrapped) {
        childConstraints = childConstraints.withFixedHeight(height - padding.amountByY)
    }

    // Measure all children and update size
    for (const child of children) {
        if (child.style.visible) {
            this.measureChild(child, childConstraints)
            if (widthWrapped) {
                width = Math.max(width, child.boxWidth + padding.amountByX)
            }
            if (heightWrapped) {
                height = Math.max(height, child.boxHeight + padding.amountByY)
            }
        }
    }
    setNodeSize(node, width, height)
}
```

**Layout Phase**:
```typescript
protected layoutChildren(
    node: ComponentNode,
    children: readonly ComponentNode[],
    x: number,
    y: number,
    width: number,
    height: number
): void {
    for (const child of children) {
        if (child.style.visible) {
            this.layoutChild(child, x, y, width, height)
        }
    }
}

protected layoutChild(
    child: ComponentNode,
    x: number,
    y: number,
    width?: number,
    height?: number
): void {
    const style = child.style
    const realWidth = width === undefined ? 0 : 
        alignX(style.horizontalAlignment, width, child.boxWidth, style.rtl)
    const realHeight = height === undefined ? 0 : 
        alignY(style.verticalAlignment, height, child.boxHeight)
    child.layout.layout(child, x + realWidth, y + realHeight)
}
```

### FlowLayout

The `FlowLayoutImpl` arranges children sequentially and serves as the foundation for Row and Column layouts. Several key properties control the layout behavior. The orientation property determines whether children are arranged horizontally (Row) or vertically (Column). The alignment property controls content alignment within the container. The gap property defines the space between children, while gapStretched specifies whether this gap can expand to fill available space. The contentStretched property determines whether the cross-axis size distributes to all children equally.

In terms of axis orientation, Row layouts use the horizontal axis as the main axis and vertical axis as the cross axis, while Column layouts invert this relationship with vertical as the main axis and horizontal as the cross axis.

The measure algorithm operates in three distinct phases. Phase 1 handles non-stretched children by measuring those with SizePolicy.Stretched on the main axis separately, accumulating content size on the main axis, and tracking the maximum cross axis size. Phase 2 processes stretched children by calculating available space after non-stretched children, distributing space evenly among them, and measuring stretched children with their allocated space. Phase 3 performs final size calculation by adding gaps between visible children, clamping to constraint bounds if necessary, and applying contentStretched if enabled.

The layout algorithm follows a four-step process. First, it calculates content size by summing children dimensions and gaps. Second, if gapStretched is enabled and space is available, it expands the gaps to fill the remaining space. Third, it calculates the main axis offset based on the specified alignment. Finally, it positions each child with appropriate alignment on the cross axis.

```typescript
protected override measureChildren(
    node: ComponentNode,
    constraints: Constraints,
    children: readonly ComponentNode[],
    width: number,
    height: number
): void {
    const padding = node.style.padding
    const isRow = this.orientation === Orientation.Horizontal
    
    // Determine which axis is wrapped
    const mainWrapped = isRow 
        ? node.style.widthPolicy === SizePolicy.Wrapped
        : node.style.heightPolicy === SizePolicy.Wrapped
    const crossWrapped = isRow
        ? node.style.heightPolicy === SizePolicy.Wrapped
        : node.style.widthPolicy === SizePolicy.Wrapped

    let childConstraints = Constraints.someThatFitsWithOffset(
        constraints,
        padding.amountByX,
        padding.amountByY
    )

    // Separate stretched and non-stretched children
    let stretched: ComponentNode[] | undefined = undefined
    let availableSize = 0

    if (!mainWrapped) {
        childConstraints = isRow
            ? childConstraints.withFixedWidth(width - padding.amountByX)
            : childConstraints.withFixedHeight(height - padding.amountByY)
        if (this.orientation === Orientation.Horizontal) {
            availableSize = (width - padding.amountByX).toInt()
            stretched = []
        }
    }
    
    // Measure non-stretched children first
    let gapCount: int = -1
    let contentSize = 0
    for (const child of children) {
        if (child.style.visible) {
            const shouldStretch = (stretched !== undefined) &&
                child.style.widthPolicy === SizePolicy.Stretched &&
                !isFinite(child.style.widthPercent)
            
            if (shouldStretch) {
                stretched.push(child)
            } else {
                this.measureChild(child, childConstraints)
                contentSize += isRow ? child.boxWidth : child.boxHeight
                // Update cross axis size...
                gapCount++
            }
        }
    }
    
    // Measure stretched children with distributed space
    if (stretched && stretched.length > 0) {
        availableSize -= this.gap * (gapCount + stretched.length)
        const cellSize = Math.max(0, availableSize / stretched.length)
        // Set constraint and measure stretched children...
    }
}
```

**Layout Algorithm**:
1. Calculate content size by summing children and gaps
2. If `gapStretched` and space available, expand gaps
3. Calculate main axis offset based on alignment
4. Position each child with alignment on cross axis

### Scrollable Flow

The `Scrollable` component extends FlowLayout with comprehensive scrolling support. It uses a `ScrollAdapter` for offset management, providing precise control over scroll position. The component supports multiple interaction methods including pointer drag, wheel scrolling, and fling animations for smooth user experience. It handles over-drag scenarios where users scroll beyond content bounds, providing visual feedback and elastic behavior. An auto-scroll to end option automatically scrolls to the bottom when new content is added, which is particularly useful for chat or log applications.

The `ScrollAdapter` manages the complex state of scrollable content. It maintains scroll offset in both absolute pixels and relative (0-1) state for flexible positioning. The adapter provides convenient methods such as `scrollBy(delta)` and `scrollTo(offset)` for programmatic scrolling control. It handles various input events including drag, wheel, and animation events, translating them into appropriate scroll movements. Additionally, it maintains content size and view size for accurate offset calculation, ensuring proper scrolling behavior regardless of content dimensions.

## Specialized Layouts

### Text Layout

The `TextLayout` handles text measurement and rendering with comprehensive typographic control. It uses Skia Paragraph for sophisticated text layout capabilities. The system supports multiple text alignment options including Start, Center, and End positioning. Text overflow can be handled through clipping, ellipsis, or allowing text to overflow its bounds. Multi-line text support includes maxLines specification for limiting line count with automatic ellipsis insertion. Fine-grained spacing control is available through both line spacing and letter spacing adjustments.

**Text Layout Options**:
```typescript
export interface TextOptions {
    textShadow?: Shadow
    fontSize: number
    fontStyle: FontStyle
    fontFamily: FontFamily
    oneline: boolean          // Force single line
    layouter: TextLayouterType // MaxIntrinsic or LongestLine
    strikeThrough: boolean
    underline: boolean
    thicknessMultiplier: number
    textOverflow: TextOverflow // Clip, Ellipsis, Overflow
    lineSpacing: number        // Coefficient relative to fontSize
    letterSpacing?: number
    textAlign: TextAlignment   // Start, Center, End
    maxLines?: number
}
```

**Measure Behavior**:
- If `oneline && !ellipsis`: layout width = Infinity
- Otherwise: layout width = constraints.maxWidth - padding
- Text height calculated by Skia Paragraph
- Size clamped to constraints and SizePolicy

### Image Layout

The `ImageLayout` handles image sizing through multiple fit modes. The Fill mode changes the image size to fit the display area without retaining the aspect ratio. None mode prevents any scaling, displaying the image at its natural size. ScaleDown mode scales the image down only when it is larger than the display area while maintaining aspect ratio. Contain mode scales the image to fit within the bounds while preserving aspect ratio, ensuring at least one dimension equals the corresponding bound. Cover mode scales the image to completely cover the bounds while maintaining aspect ratio, with at least one dimension equaling the bound.

The measure behavior for images follows specific patterns. For Wrapped dimensions, the layout adds the painter size multiplied by the scale factor to determine the final dimensions. It respects the deprecated `keepAspectRatio` property (developers should use ImageFit instead) and supports various alignment and repeat modes for flexible image presentation.

## Alignment System

The alignment system supports both absolute and RTL-aware positioning through a comprehensive set of alignment options. HorizontalAlignment provides five options: Left, Center, Right, Start, and End for positioning along the horizontal axis. VerticalAlignment offers three options: Top, Center, and Bottom for vertical positioning. The Alignment type combines horizontal and vertical alignments into composite values such as LeftTop, Center, or EndBottom for precise two-dimensional positioning.

The system provides robust RTL support through relative alignment options. The `Start` option maps to `Left` in left-to-right contexts but to `Right` in right-to-left contexts. Conversely, `End` maps to `Right` in left-to-right contexts but to `Left` in right-to-left contexts. The `absoluteAlignment()` function handles conversion from these relative alignments to absolute positions based on the RTL flag, enabling consistent layouts across different writing directions.

## API Usage

### Setting Node Position and Size

The layout system provides utility functions for managing node geometry. The `setNodeSize` function handles setting the dimensions of a node while respecting size constraints. It clamps the size to the style minimum and maximum values for Wrapped policy and returns true if the size actually changed, marking the node geometry as dirty when necessary. The `setNodePosition` function sets the node position relative to its parent and returns true if the position changed.

### Getting Size from Constraints

The system provides functions for calculating appropriate sizes from constraints. The `getWidthForConstraints` function determines the appropriate width based on the SizePolicy. For Fixed policy, it returns the style width value. For Stretched policy, it returns the maximum size or parent maximum size if Infinity, with percentage support through widthPercent. For Wrapped policy, it returns the padding amount as a minimum value. The `getHeightForConstraints` function follows the same logic for the height dimension.

## Style Integration

Layout integrates seamlessly with the style system through multiple properties. The padding property uses Indents that are subtracted from constraints before being passed to children, ensuring proper spacing calculations. The widthPolicy and heightPolicy properties specify the SizePolicy for each dimension, determining how components respond to size constraints. The width and height properties provide fixed size values when explicit sizing is required. The minWidth and maxWidth properties establish bounds for Wrapped size calculations. The horizontalAlignment and verticalAlignment properties control child position within the parent container. The widthPercent and heightPercent properties enable percentage-based sizing for the Stretched policy, allowing flexible responsive layouts.

## Indents System

The `Indents` class handles padding and spacing:

```typescript
export class Indents {
    start: number    // Left in LTR, Right in RTL
    top: number
    end: number      // Right in LTR, Left in RTL
    bottom: number
    
    get amountByX(): number  // start + end
    get amountByY(): number  // top + bottom
}
```

RTL-aware layout uses `start` instead of `left` and `end` instead of `right`.

## Implementation Examples

### Custom Layout Example

To implement a custom layout:

```typescript
export class MyCustomLayout implements Layout {
    measure(node: ComponentNode, constraints: Constraints): void {
        // Calculate size based on constraints and children
        let width = /* calculation */
        let height = /* calculation */
        
        // Measure children with appropriate constraints
        for (const child of node.components) {
            const childConstraints = Constraints.someThatFitsWithOffset(
                constraints,
                node.style.padding.amountByX,
                node.style.padding.amountByY
            )
            child.layout.measure(child, childConstraints)
        }
        
        setNodeSize(node, width, height)
        node.recordLastConstraints(constraints)
    }
    
    layout(node: ComponentNode, x: number, y: number): void {
        setNodePosition(node, x, y)
        
        // Position children
        for (const child of node.components) {
            child.layout.layout(child, childX, childY)
        }
    }
}
```

### Using Layout in Component

```typescript
@memo
export function MyContainer(style: Style, content: () => void): void {
    Component(ThemeStyle("Container"), () => {
        UseComponentInfo({ name: "MyContainer" })
        UseLayout(new MyCustomLayout())
        UseStyle(style)
        content()
    })
}
```

## Constraint Propagation Examples

### Example 1: Simple Box Layout

Consider a simple container with two text children:

```
Window (1000x800)
└── Container (Wrapped, padding: 20)
    ├── Text "Hello" (Wrapped)
    └── Text "World" (Wrapped)
```

**Measure Phase**:

1. Window provides Constraints: width [0-1000], height [0-800] to Container
2. Container has Wrapped policy and padding=20, so it starts with:
   - width = 20 (padding.amountByX)
   - height = 20 (padding.amountByY)
3. Container creates child constraints: width [0-980], height [0-780]
4. Measures "Hello" → returns 50x30
5. Container updates: width = max(20, 50+20) = 70, height = max(20, 30+20) = 50
6. Measures "World" → returns 50x30
7. Container final size: width = 70, height = 50
8. Container reports 70x50 to Window

**Layout Phase**:

1. Window positions Container at (0, 0)
2. Container positions "Hello" at (20, 20) with center alignment
3. Container positions "World" at (20, 20) with center alignment (stacked)

### Example 2: Row with Mixed Policies

```
Container (Stretched, 1000x100)
└── Row (Stretched width, Wrapped height, gap: 10)
    ├── Button (Fixed 100x40)
    ├── Spacer (Stretched)
    └── Button (Fixed 100x40)
```

**Measure Phase**:

1. Container provides Constraints: width [0-1000], height [0-100] to Row
2. Row has Stretched width, Wrapped height:
   - Initial width = 1000 (from getWidthForConstraints)
   - Initial height = 0 (padding)
3. Row measures children:
   - Button 1 (Fixed): constraint width=100 → returns 100x40
   - Spacer (Stretched): constraint width=1000 → returns 1000x40
   - Button 2 (Fixed): constraint width=100 → returns 100x40
4. Row calculates final:
   - width = 1000 (Stretched)
   - height = max(40, 40, 40) + padding = 40

**Layout Phase**:

1. Container positions Row at (0, 0)
2. Row positions:
   - Button 1 at x=0, y=centered
   - Spacer at x=110, y=centered (fills to 890)
   - Button 2 at x=900, y=centered

### Example 3: Nested Constraints

```
Outer (Wrapped, padding: 10)
└── Middle (Stretched, padding: 5)
    └── Inner (Wrapped)
        └── Text "Content"
```

**Constraint Flow**:

1. Outer (no parent): Constraints.bounds(0, Infinity, 0, Infinity) → width [0-∞], height [0-∞]
2. Outer creates child constraints with offset:
   - Middle gets: Constraints.someThatFitsWithOffset(outer, 10, 10)
   - But Middle is Stretched, so: Constraints.withOffset(outer, 10, 10)
   - width [-10-∞], height [-10-∞] (the minimum follows the offset down, the maximum stays Infinity)
3. Middle creates child constraints:
   - Inner gets: Constraints.someThatFitsWithOffset(middle, 5, 5)
   - width [0-∞], height [0-∞]
4. Inner measures Text → 60x20
5. Inner reports 60x20 to Middle
6. Middle (Stretched with Infinity) falls back to content size
7. Final sizes bubble up with padding additions

## Common Layout Patterns

### Pattern 1: Centered Content

```typescript
@memo
export function CenteredBox(style: Style, content: () => void): void {
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.Center
    }, content)
}
```

**Usage**:
```typescript
CenteredBox({ width: 400, height: 300 }) {
    Text("Centered Text", { fontSize: 24 })
}
```

### Pattern 2: Header-Content-Footer

```typescript
@memo
export function VerticalLayout(style: Style, content: () => void): void {
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        contentGap: 0
    }, content)
}
```

**Usage**:
```typescript
VerticalLayout({ width: 400, height: 600 }) {
    // Header: Fixed height
    Container({
        height: 60,
        widthPolicy: SizePolicy.Stretched,
        color: Color.Blue
    }) {
        Text("Header")
    }
    
    // Content: Stretched to fill
    Container({
        heightPolicy: SizePolicy.Stretched,
        widthPolicy: SizePolicy.Stretched
    }) {
        // Main content here
    }
    
    // Footer: Fixed height
    Container({
        height: 40,
        widthPolicy: SizePolicy.Stretched,
        color: Color.Gray
    }) {
        Text("Footer")
    }
}
```

### Pattern 3: Responsive Grid

```typescript
@memo
export function ResponsiveGrid(
    columns: number,
    gap: number,
    style: Style,
    content: () => void
): void {
    // Calculate item width based on available space
    const itemWidth = (style.width ?? 400) / columns - gap * (columns - 1) / columns
    
    Column({
        widthPolicy: SizePolicy.Stretched,
        contentGap: gap
    }) {
        // Content would need to be organized into rows
        content()
    }
}
```

### Pattern 4: Aspect Ratio Container

```typescript
@memo
export function AspectRatioContainer(
    aspectRatio: number,  // width / height
    style: Style,
    content: () => void
): void {
    // This would require a custom layout that:
    // 1. Measures child to get natural size
    // 2. Adjusts size to match aspect ratio
    // 3. Passes adjusted constraints to child
    
    Container({
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped
    }) {
        UseLayout(new AspectRatioLayout(aspectRatio))
        UseStyle(style)
        content()
    }
}
```

## Performance Optimization Strategies

### 1. Avoid Unnecessary Re-measurement

**Problem**: Every layout pass measures all children, even if constraints haven't changed.

**Solution**: `BoxLayout.measureChild` offers the constraints to a child only when they differ from the ones recorded by the previous measure — `constraints.similarTo(child.lastConstraints)` compares all six numbers within the tolerance of `similar`, short-circuiting on reference equality — or when the child is geometry-dirty. This is the `measure()` contract: a layout must record its offer with `node.recordLastConstraints(constraints)` before returning, or the child is re-measured on every pass.

```typescript
protected measureChild(
    child: ComponentNode,
    constraints: Constraints
): void {
    if (!constraints.similarTo(child.lastConstraints)) {
        child.layout.measure(child, constraints)
    } else if (child.geometryDirty) {
        if (!child.scrollDirty || child.hasGeometrySizeChange) {
            child.layout.measure(child, constraints)
        }
    }
}
```

### 2. Minimize Constraint Calculations

**Problem**: Creating new Constraints objects for every child adds allocator pressure.

**Solution**: Reuse constraint objects when possible:

```typescript
// Bad: Creates new constraints for each child
for (const child of children) {
    const childConstraints = Constraints.someThatFitsWithOffset(
        constraints, 
        padding.amountByX, 
        padding.amountByY
    )
    child.layout.measure(child, childConstraints)
}

// Better: Reuse constraint object
const childConstraints = Constraints.someThatFitsWithOffset(
    constraints, 
    padding.amountByX, 
    padding.amountByY
)
for (const child of children) {
    child.layout.measure(child, childConstraints)
}
```

### 3. Lazy Measurement for Scrollable Content

**Problem**: Measuring all children in a long scrollable list is expensive.

**Solution**: Use `LazyScrollAdapter` (not covered in this document) or implement viewport-based measurement:

```typescript
// Only measure visible children
const visibleChildren = children.filter((child, index) => {
    const childPosition = index * (itemHeight + gap)
    return childPosition >= scrollOffset && 
           childPosition <= scrollOffset + viewportHeight
})
```

### 4. Avoid Double Measurement When Possible

**Problem**: Double measurement occurs when a layout needs to measure children twice to determine sizing.

**Solution**: Cache child sizes and use cached values for second pass:

```typescript
// Bad: Always measures twice
class MyLayout {
    measure(node, constraints) {
        // First pass
        for (const child of children) {
            child.layout.measure(child, looseConstraints)
        }
        // Calculate sizes...
        // Second pass
        for (const child of children) {
            child.layout.measure(child, tightConstraints)
        }
    }
}

// Better: Cache results
class MyLayout {
    private cachedSizes = new Map<ComponentNode, Size>()
    
    measure(node, constraints) {
        // Check cache first
        for (const child of children) {
            if (this.cachedSizes.has(child)) {
                // Use cached size
            } else {
                child.layout.measure(child, looseConstraints)
                this.cachedSizes.set(child, {width: child.boxWidth, height: child.boxHeight})
            }
        }
    }
}
```

## Troubleshooting Guide

### Issue: Component Not Taking Expected Size

**Symptoms**: Component appears larger or smaller than intended.

**Possible Causes**:
1. SizePolicy mismatch (Wrapped vs Stretched vs Fixed)
2. Parent constraints are too restrictive
3. Padding not accounted for
4. Child constraints not properly set

**Debugging Steps**:
1. Check SizePolicy for both component and parent
2. Verify constraints being passed to measure
3. Check padding values on parent
4. Verify child constraints in layout implementation

**Example Fix**:
```typescript
// Problem: Text not wrapping
Text("Long text...", {
    widthPolicy: SizePolicy.Stretched  // Wrong: forces to max width
})

// Solution: Let text determine its width
Text("Long text...", {
    widthPolicy: SizePolicy.Wrapped  // Correct: wraps to content
})
```

### Issue: Layout Performance Degradation

**Symptoms**: UI becomes slow with many components or nested layouts.

**Possible Causes**:
1. Excessive double measurement
2. Measuring invisible children
3. Constraint object creation in loops
4. Deep nesting of Wrapped containers

**Solutions**:
1. Profile measurement calls
2. Use visibility checks before measuring
3. Reuse constraint objects
4. Flatten layout hierarchy where possible

### Issue: Infinite Layout Loop

**Symptoms**: Application hangs, layout never completes.

**Possible Causes**:
1. Circular dependency in size calculations
2. Layout modifies constraints during measurement
3. Size depends on layout result

**Prevention**:
```typescript
// Good: Measurement only determines size
measure(node, constraints) {
    // Only read from node and constraints
    // Only write to node.size
}

// Bad: Measurement affects layout
measure(node, constraints) {
    // Don't modify constraints during measurement
    // Don't trigger layout during measurement
}
```

## Real-World Usage Examples

### Example 1: Card Component

```typescript
@memo
export function Card(
    title: string,
    content: string,
    style: Style = {}
): void {
    Container({
        ...style,
        widthPolicy: style.widthPolicy ?? SizePolicy.Wrapped,
        heightPolicy: style.heightPolicy ?? SizePolicy.Wrapped,
        padding: Indents.fromLTRB(16, 16, 16, 16),
        cornerRadius: 8,
        shadow: Shadow.elevated(2)
    }) {
        Column({
            widthPolicy: SizePolicy.Wrapped,
            contentGap: 8
        }) {
            Text(title, {
                fontSize: 18,
                fontStyle: FontStyle.BOLD,
                widthPolicy: SizePolicy.Wrapped
            })
            Text(content, {
                fontSize: 14,
                widthPolicy: SizePolicy.Wrapped,
                maxLines: 3,
                textOverflow: TextOverflow.Ellipsis
            })
        }
    }
}
```

### Example 2: Form Layout

```typescript
@memo
export function FormField(
    label: string,
    placeholder: string,
    style: Style = {}
): void {
    Column({
        widthPolicy: SizePolicy.Stretched,
        contentGap: 4
    }) {
        Text(label, {
            fontSize: 14,
            widthPolicy: SizePolicy.Wrapped
        })
        TextField({
            hint: placeholder,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Fixed,
            height: 40
        })
    }
}

@memo
export function FormLayout(style: Style, content: () => void): void {
    Column({
        widthPolicy: style.widthPolicy ?? SizePolicy.Stretched,
        heightPolicy: style.heightPolicy ?? SizePolicy.Wrapped,
        contentGap: 16,
        padding: Indents.fromLTRB(24, 24, 24, 24)
    }) {
        content()
    }
}
```

### Example 3: Navigation Bar

```typescript
@memo
export function NavigationBar(
    title: string,
    style: Style = {}
): void {
    Container({
        ...style,
        height: 56,
        widthPolicy: SizePolicy.Stretched,
        padding: Indents.fromLTRB(16, 0, 16, 0),
        color: style.color ?? Color.White
    }) {
        Row({
            widthPolicy: SizePolicy.Stretched,
            contentHorizontalAlignment: HorizontalAlignment.Center,
            contentVerticalAlignment: VerticalAlignment.Center
        }) {
            // Back button (left)
            Container({
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped
            }) {
                Icon(24, "icons/back.svg")
            }
            
            // Title (center)
            Text(title, {
                fontSize: 20,
                fontStyle: FontStyle.MEDIUM,
                widthPolicy: SizePolicy.Wrapped,
                horizontalAlignment: HorizontalAlignment.Center
            })
            
            // Actions (right)
            Container({
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped
            }) {
                Icon(24, "icons/menu.svg")
            }
        }
    }
}
```

### Example 4: List Item with Avatar

```typescript
@memo
export function ListItem(
    avatar: string,
    title: string,
    subtitle: string,
    style: Style = {}
): void {
    Container({
        ...style,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        padding: Indents.fromLTRB(16, 12, 16, 12),
        cornerRadius: 8
    }) {
        Row({
            widthPolicy: SizePolicy.Stretched,
            contentGap: 12
        }) {
            // Avatar
            ImageCore(avatar, {
                width: 40,
                height: 40,
                imageFit: ImageFit.Cover,
                cornerRadius: 20
            })
            
            // Content
            Column({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                contentGap: 4
            }) {
                Text(title, {
                    fontSize: 16,
                    fontStyle: FontStyle.MEDIUM,
                    widthPolicy: SizePolicy.Wrapped
                })
                Text(subtitle, {
                    fontSize: 14,
                    color: Color.Gray,
                    widthPolicy: SizePolicy.Wrapped,
                    maxLines: 2,
                    textOverflow: TextOverflow.Ellipsis
                })
            }
        }
    }
}
```

## Migration from Other Frameworks

### From Flutter

Developers transitioning from Flutter will find familiar concepts with different terminology. Flutter's `BoxConstraints` maps to Koala's `Constraints`, where `BoxConstraints.tight(width)` becomes `Constraints.fixed(width, height)` and `BoxConstraints.loose(Size.infinite)` becomes `Constraints.bounds(0, Infinity, 0, Infinity)`. Flutter's `MainAxisSize` corresponds to Koala's `SizePolicy`, with `MainAxisSize.min` mapping to `SizePolicy.Wrapped` and `MainAxisSize.max` mapping to `SizePolicy.Stretched`.

### From CSS Flexbox

The CSS Flexbox model maps to Koala's FlowLayout alignment system. The CSS `justify-content` property translates to FlowLayout alignment, where `flex-start` becomes `Alignment.StartTop` or `Alignment.StartCenter`, `center` becomes `Alignment.Center`, and space distribution modes like `space-between` and `space-around` use gapStretched or custom layout implementations. The CSS `align-items` property maps to FlowLayout cross-axis alignment, with `flex-start` becoming `VerticalAlignment.Top`, `center` becoming `VerticalAlignment.Center`, and `stretch` using contentStretched or SizePolicy.Stretched.

### From Jetpack Compose

Jetpack Compose developers will recognize similar constraint-based concepts. Compose's `Constraints` concept is similar to Koala's `Constraints`, though with different APIs. Compose uses `minWidth`/`maxWidth` properties, and Koala keeps the same four bounds as plain numbers on one immutable object, with the resolved closest-parent bounds alongside them. For modifiers, `Modifier.wrapContentSize()` translates to `SizePolicy.Wrapped` and `Modifier.fillMaxWidth()` translates to `SizePolicy.Stretched`.

## Advanced Topics

### Custom Layout with Aspect Ratio

```typescript
export class AspectRatioLayout implements Layout {
    constructor(private readonly aspectRatio: number) {}
    
    measure(node: ComponentNode, constraints: Constraints): void {
        const children = node.components
        if (children.length === 0) {
            setNodeSize(node, 0, 0)
            node.recordLastConstraints(constraints)
            return
        }
        
        const padding = node.style.padding ?? Indents.Zero
        const childConstraints = Constraints.someThatFitsWithOffset(
            constraints,
            padding.amountByX,
            padding.amountByY
        )
        
        // Measure child to get natural size
        const child = children[0]
        child.layout.measure(child, childConstraints)
        
        // Calculate size that maintains aspect ratio
        let width = child.boxWidth + padding.amountByX
        let height = child.boxHeight + padding.amountByY
        
        const currentRatio = width / height
        if (currentRatio > this.aspectRatio) {
            // Too wide, reduce width
            width = height * this.aspectRatio
        } else {
            // Too tall, reduce height
            height = width / this.aspectRatio
        }
        
        // Clamp to constraints
        width = Math.max(0, Math.min(width, constraints.maxWidth))
        height = Math.max(0, Math.min(height, constraints.maxHeight))
        
        setNodeSize(node, width, height)
        node.recordLastConstraints(constraints)
    }
    
    layout(node: ComponentNode, x: number, y: number): void {
        setNodePosition(node, x, y)
        
        const children = node.components
        if (children.length === 0) return
        
        const padding = node.style.padding ?? Indents.Zero
        const child = children[0]
        const childX = x + padding.start
        const childY = y + padding.top
        const childWidth = node.boxWidth - padding.amountByX
        const childHeight = node.boxHeight - padding.amountByY
        
        child.layout.layout(child, childX, childY)
    }
}
```

### Constrained Layout with Minimum Size

```typescript
export class ConstrainedLayout extends BoxLayout {
    constructor(
        private readonly minWidth: number = 0,
        private readonly minHeight: number = 0,
        private readonly maxWidth: number = Infinity,
        private readonly maxHeight: number = Infinity
    ) {
        super()
    }
    
    override measure(node: ComponentNode, constraints: Constraints): void {
        // Narrow the offer to fit the padded content box, then tighten it further
        // with this layout's own minimum and maximum.
        const fitted = Constraints.someThatFitsWithOffset(
            constraints,
            node.style.padding.amountByX,
            node.style.padding.amountByY
        )
        const constrained = fitted.withWidthBounds(
            Math.max(this.minWidth, fitted.minWidth),
            Math.min(this.maxWidth, fitted.maxWidth)
        ).withHeightBounds(
            Math.max(this.minHeight, fitted.minHeight),
            Math.min(this.maxHeight, fitted.maxHeight)
        )

        // Measure with the narrowed constraints. BoxLayout records the offer it is
        // given, so we restore the original afterwards: the parent compares its own
        // offer against that record, and the narrowed one would never match it.
        super.measure(node, constrained)
        node.recordLastConstraints(constraints)
    }
}
```

## Quick Reference

### SizePolicy Decision Tree

```
Need component size?
├─ Should it shrink to fit content?
│  └─ YES → SizePolicy.Wrapped
├─ Should it fill available space?
│  └─ YES → SizePolicy.Stretched
└─ Should it have fixed size?
   └─ YES → SizePolicy.Fixed (with width/height in style)
```

### Common Layout Patterns

| Pattern | Layout | SizePolicy | Use Case |
|---------|--------|------------|----------|
| Stack children | BoxLayout | Wrapped | Overlays, z-index |
| Horizontal sequence | Row (FlowLayout) | Stretched | Toolbars, button rows |
| Vertical sequence | Column (FlowLayout) | Stretched | Forms, lists |
| Scrollable content | ScrollableRow/Column | Stretched | Long content |
| Center content | BoxLayout + alignment | Stretched | Modals, dialogs |

### Constraint Ranges

| Range | Min | Max | Usage |
|-------|-----|-----|-------|
| Exact | X | X | Fixed size |
| Bounded | X | Y (Y > X) | Range constraint |
| Unrestricted | 0 | Infinity | Scrollable areas |

### Alignment Options

| Horizontal | Vertical | Combined | Description |
|------------|----------|----------|-------------|
| Left/Center/Right | Top/Center/Bottom | e.g., LeftTop | Absolute positioning |
| Start/End | - | e.g., StartTop | RTL-aware |

## Summary

The Koala layout engine provides a flexible, performant constraint-based system for UI layout with several key advantages. Predictable sizing is achieved through top-down constraint propagation that ensures consistent sizing across the component tree. Efficiency comes from minimal object allocation and dirty flag optimization that reduces unnecessary computation. Flexibility is provided through support for wrapped, stretched, and fixed sizing policies that accommodate various layout requirements. Extensibility is enabled through the clean Layout interface that allows developers to implement custom layouts. RTL support is built directly into the system with right-to-left layout awareness. Scrolling functionality is integrated through the scroll adapter for scrollable containers. The system is designed with performance optimization in mind, specifically to minimize double measurement and allocator pressure.

The design balances simplicity with power, enabling both straightforward box layouts and complex sequential arrangements while maintaining good performance characteristics. The constraint-based approach ensures that layouts behave predictably across different screen sizes and orientations, making it well-suited for modern responsive applications. The framework's philosophy of restricting constraints as little as possible, combined with clear separation between measure and layout phases, creates a system that is both easy to understand and powerful enough to handle complex UI requirements. The lack of margin support, while initially seeming restrictive, simplifies the mental model and improves performance by avoiding margin collapse calculations.
