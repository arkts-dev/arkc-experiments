/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

// Maps a resolved render tree onto the arkui3 framework. Each registered
// component owns a distinct `@memo` render function (a distinct callsite), the
// same structural trick a2ui uses so every component type reconciles cleanly.
//
// The runtime (state + action dispatch + component registry) is provided as a
// context-local, mirroring a2ui's `provideSurfaceManager`/`currentSurfaceState`.

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    MutableState,
    RepeatByArray,
    contextLocalScope,
    contextLocalValue,
} from 'arkui.incremental.runtime'
import {
    TextCommitReason,
    Alignment,
    AmbientTheme,
    Button,
    ButtonCornersType,
    ButtonStyle,
    ButtonViewType,
    Card,
    CardStyle,
    CheckBox,
    CheckedButtonStyle,
    CircularProgress,
    Color,
    Colors,
    colorToTone,
    Divider,
    DividerAxis,
    DividerStyle,
    Gradient,
    LinearGradient,
    Column,
    Container,
    HorizontalAlignment,
    IconByPathSVG,
    Layer,
    OnKeyDown,
    OrderType,
    Orientation,
    ScrollBar,
    ScrollBarDisplayMode,
    Scrollable,
    OrientedFlowStyle,
    PaletteModel,
    ProgressBar,
    ProgressBarStyle,
    Row,
    SizePolicy,
    Spacer,
    Style,
    Text,
    TextAlignment,
    TextField,
    TextStyle,
    Theme,
    ThemeStyle,
    UseComponentInfo,
    UseStyle,
    UseTextOptions,
    VerticalAlignment,
    indents,
    rememberScrollAdapter,
    rememberTextFieldState,
    shadowBlur,
    stroke,
    withTheme
} from "arktsx.ui"
import { FontStyle, Key, KeyboardEvent, Point, PointerEvent } from "arktsx.graphics"
import { ViewProgram } from "./ast"
import { applyBoxStyle, applyTextStyle, hasBoxKeys, hasTextKeys, parseColorOrUndefined, parseStyleProp } from "./style-hatch"
import { ActionDispatcher, PropKind, RenderNode, Value, evaluateProgram } from "./runtime"
import { DEFAULT_ICON_SIZE, resolveIconPath, unknownIconText } from "./icons"
import { DealUiTheme, DealUiDarkTheme, atTone, snapToThemeHue, themeFromAccent } from "./theme"

const DEAL_UI_RUNTIME_NAME = "arktsx.ui.deal-ui.currentRuntime"

// Set by DealUiSurface just before it renders and read by the colour resolvers to
// decide whether an explicit chromatic literal is snapped onto the theme's hue
// families. A plain module value, not a context-local: the flag is fixed for a
// given program (the presence of a `ui.Theme(accent:)` wrapper), and a
// context-local scope here would add a memo boundary that caches the render tree
// across program swaps — the previous program stays on screen.
let gThemed: boolean = false

// The label size both button shapes share. The framework's own label path and
// the icon row's Text must agree, or a button changes type size the moment an
// icon is added.
const BUTTON_LABEL_FONT_SIZE: int = 16
// Matches the label; not author-settable, so a model cannot shrink a button's
// glyph below legibility.
const BUTTON_ICON_SIZE: int = 20
const BUTTON_ICON_GAP: int = 8

/**
 * Id stamped on the rendered surface root, under the property name the
 * aesthetics walker reads. It lets `collectCaseScope` scope the judgement to
 * the DEAL UI subtree — so L0 metrics and the L3 screenshot cover the rendered
 * view only, not the player's toolbar and window chrome around it (which would
 * otherwise be reported as empty space).
 */
export const DEAL_UI_SURFACE_ID: string = "dealUiSurface"

export type DealUiComponentBuilder = @memo (node: RenderNode, @memo content?: () => void) => void

export class ComponentDescriptor {
    readonly name: string
    readonly renderFunction: DealUiComponentBuilder

    constructor(name: string, @memo render: (node: RenderNode) => void) {
        this(name, @memo (node: RenderNode, @memo content?: () => void) => {
            render(node)
        })
    }

    constructor(name: string, renderFunction: DealUiComponentBuilder) {
        this.name = name
        this.renderFunction = renderFunction
    }
}

export class ComponentRegistry {
    private entries: Map<string, ComponentDescriptor> = new Map<string, ComponentDescriptor>()

    register(descriptor: ComponentDescriptor): void {
        this.entries.set(descriptor.name, descriptor)
    }

    get(name: string): ComponentDescriptor | undefined {
        return this.entries.get(name)
    }
}

/** Per-mounted-root runtime: committed state, action dispatch, the component registry, and the palette model. */
export class DealUiRuntime {
    readonly state: MutableState<Value>
    readonly dispatch: ActionDispatcher
    readonly registry: ComponentRegistry
    readonly model: MutableState<PaletteModel>

    constructor(state: MutableState<Value>, dispatch: ActionDispatcher, registry: ComponentRegistry,
        model: MutableState<PaletteModel>) {
        this.state = state
        this.dispatch = dispatch
        this.registry = registry
        this.model = model
    }
}

@memo
export function provideDealUiRuntime(runtime: DealUiRuntime, @memo content: () => void): void {
    contextLocalScope(DEAL_UI_RUNTIME_NAME, runtime, content)
}

@memo
export function currentDealUiRuntime(): DealUiRuntime {
    return contextLocalValue<DealUiRuntime>(DEAL_UI_RUNTIME_NAME)
}

/**
 * Whether the current surface is in improvement mode — the program carries a
 * `ui.Theme(accent:)` wrapper. True enables the M3 chromatic remap; false (the
 * default, plain-blue mode) leaves explicit chromatic colours untouched. Read
 * from the module flag that DealUiSurface sets just before it renders.
 */
function themedMode(): boolean {
    return gThemed
}

export function buildBuiltinRegistry(): ComponentRegistry {
    const registry = new ComponentRegistry()
    registerBuiltinComponents(registry)
    return registry
}

export /**
 * Both button kinds, which differ in name alone — `TaskButton` is the row-level
 * spelling of `Button`. Registered twice rather than merged, because the
 * runtime's reconciliation needs a distinct @memo callsite per name.
 */
@memo
function ButtonBody(node: RenderNode): void {
    const invoke = findActionProp(node, "onClick")
    const label = findStringProp(node, "text")
    const spec = findStringProp(node, "icon")
    // Without an icon the framework's own label is used, which brings the
    // theme's hover/press text colors and disabled handling with it.
    if (spec.length === 0) {
        const plain = buttonStyleOf(node, invoke)
        plain.text = label
        Button(plain)
        return
    }
    // A Button lays its children out as a box, not a row: the label it generates
    // from `text` and a content closure would be stacked on top of each other, so
    // the icon case passes an empty label and builds the row (icon, label) itself.
    const icon = buttonStyleOf(node, invoke)
    // The glyph takes the button's own ink — the colour the framework's label
    // resolves per variant — so the icon never disagrees with the word beside
    // it. In the dark an outlined button's glyph must stay on `base.primary`,
    // not fall to the near-black onPrimary, or it reads as a dark smudge next
    // to a light-blue label on a dark page.
    const glyph = icon.foreground ?? buttonInkOf(node)
    Button(icon, @memo () => {
        ButtonIconRow(node, resolveIconPath(spec), spec, label, glyph)
    })
}

export function registerBuiltinComponents(registry: ComponentRegistry): void {
    registry.register(new ComponentDescriptor("Column",
        @memo (node: RenderNode, @memo content?: () => void): void => {
            Column(columnStyleOf(node)) {
                content?.()
            }
        }))
    registry.register(new ComponentDescriptor("Root",
        @memo (node: RenderNode, @memo content?: () => void): void => {
            Column(columnStyleOf(node)) {
                content?.()
            }
        }))
    // `ui.Theme(accent: …) { … }` scopes its subtree to a theme derived from one
    // colour, overriding only the accent slots of the ambient deal-ui theme.
    // Brightness still comes from the ambient theme (set by the client's light/
    // dark switch in `DealUiSurface`), so the wrapper re-themes correctly when
    // the setting flips; a missing or unparseable accent just renders the body.
    registry.register(new ComponentDescriptor("Theme",
        @memo (node: RenderNode, @memo content?: () => void): void => {
            const accent = findColorProp(node, "accent")
            if (accent === undefined) {
                content?.()
                return
            }
            const model = currentDealUiRuntime().model.value
            withTheme(themeFromAccent(accent, AmbientTheme().isDark, model)) {
                content?.()
            }
        }))
    // A Row sizes to its content: a Column stretching to fill is right for the page
    // root, but a Row is nearly always a sub-line (an icon and its label). The
    // `style` prop can override either policy when a row must fill.
    registry.register(new ComponentDescriptor("Row",
        @memo (node: RenderNode, @memo content?: () => void): void => {
            Row(rowStyleOf(node)) {
                content?.()
            }
        }))
    registry.register(new ComponentDescriptor("Modal",
        @memo (node: RenderNode, @memo content?: () => void): void => {
            const onEscape = findActionProp(node, "onEscape")
            Layer({ modal: true, orderType: OrderType.OnTop }) {
                Container({
                    sizePolicy: SizePolicy.Stretched,
                    backgroundColor: Color.Black.withAlpha(160),
                    padding: indents(24),
                }) {
                    Column({
                        contentGap: findSpacing(node),
                        contentAlignment: Alignment.LeftTop,
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                    }) {
                        content?.()
                    }
                }
                OnKeyDown((event: KeyboardEvent): void => {
                    const fire = onEscape
                    if (fire !== undefined) {
                        if (event.key === Key.Escape) {
                            fire(undefined)
                        }
                    }
                })
            }
        }))
    registry.register(new ComponentDescriptor("Card",
        @memo (node: RenderNode, @memo content?: () => void): void => {
            Card(cardStyleOf(node, AmbientTheme().colors)) {
                content?.()
            }
        }))
    // The structure and measure three: a rule, a gap, and how far along something
    // is. Each is one framework component with scalar attributes, so none of them
    // needed new machinery — only a mapping and the props a writer sets.
    registry.register(new ComponentDescriptor("Divider",
        @memo (node: RenderNode): void => {
            const style: DividerStyle = {}
            const thickness = findNumberProp(node, "thickness")
            if (thickness !== undefined) {
                style.lineWidth = thickness
            }
            // A rule between stacked blocks is horizontal and one between side-by-side
            // blocks is vertical; the writer says which by name, since neither is a
            // default the other can be inferred from.
            if (findStringProp(node, "axis") === "vertical") {
                style.axis = DividerAxis.Vertical
            }
            const color = findColorProp(node, "color")
            if (color !== undefined) {
                style.color = color
            }
            Divider(style)
        }))
    registry.register(new ComponentDescriptor("Spacer",
        @memo (node: RenderNode): void => {
            // Both spans are read as written: a fixed gap is what a spacer *is* here,
            // and one that grew to fill would be the layout's business, not the
            // component's.
            const width = findNumberProp(node, "width") ?? 0
            const height = findNumberProp(node, "height") ?? 0
            Spacer(width, height, findColorProp(node, "color"))
        }))
    registry.register(new ComponentDescriptor("ProgressBar",
        @memo (node: RenderNode): void => {
            // DEAL spells progress the way every progress bar does: 0 to 100. The
            // framework clamps, so a state that overshoots draws full rather than
            // inverting.
            const value = findNumberProp(node, "value") ?? 0
            const style: ProgressBarStyle = {}
            const color = findColorProp(node, "color")
            if (color !== undefined) {
                style.progressColor = color
            }
            const height = findNumberProp(node, "height")
            if (height !== undefined) {
                style.height = height
            }
            ProgressBar(value, style)
        }))
    registry.register(new ComponentDescriptor("Checkbox",
        @memo (node: RenderNode): void => {
            const style: CheckedButtonStyle = {}
            const label = findStringProp(node, "label")
            if (label.length > 0) {
                style.text = label
            }
            const invoke = findActionProp(node, "onChange")
            // Toggling is the screen's job, not the control's: the box reports that it
            // was pressed and the action writes the state that decides whether it is
            // checked — the same contract `Button` has here, and the reason a checkbox
            // reads as `checked: state.done` plus `onChange: action app.Toggle`.
            style.onClick = buttonOnClick(invoke, findPayloadValue(node))
            const color = findColorProp(node, "color")
            if (color !== undefined) {
                style.foreground = color
            }
            CheckBox(findBoolProp(node, "checked"), style)
        }))
    registry.register(new ComponentDescriptor("Text",
        @memo (node: RenderNode): void => {
            Text(findStringProp(node, "value"), textStyleOf(node, AmbientTheme().colors, themedMode()))
        }))
    registry.register(new ComponentDescriptor("IntText",
        @memo (node: RenderNode): void => {
            Text(intTextValue(node), textStyleOf(node, AmbientTheme().colors, themedMode()))
        }))
    registry.register(new ComponentDescriptor("Button",
        @memo (node: RenderNode): void => {
            ButtonBody(node)
        }))
    registry.register(new ComponentDescriptor("TaskButton",
        @memo (node: RenderNode): void => {
            ButtonBody(node)
        }))
    registry.register(new ComponentDescriptor("Input",
        @memo (node: RenderNode): void => {
            const state = rememberTextFieldState(findStringProp(node, "value"))
            const onChange = findActionProp(node, "onChange")
            const onSubmit = findActionProp(node, "onSubmit")
            const onBlur = findActionProp(node, "onBlur")
            // The policies are load-bearing, not decoration. A field with no
            // width or height defaults to Stretched on BOTH axes, and a
            // stretched field inside a wrapped column never settles its height:
            // the frame loop spins (passes=N drawn=false) and the whole layout
            // collapses around it. a2ui's own TextField pins the same pair.
            TextField(state, {
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                oneline: true,
                blinkPeriod: 1000,
                placeholderText: findStringProp(node, "accessibilityLabel"),
                onValueChanged: submitOnValue(onChange),
                onValueCommitted: inputOnValueCommitted(onSubmit, onBlur),
            })
        }))
    registry.register(new ComponentDescriptor("Spinner",
        @memo (node: RenderNode): void => {
            CircularProgress(undefined, { horizontalAlignment: HorizontalAlignment.Left })
        }))
    registry.register(new ComponentDescriptor("Icon",
        @memo (node: RenderNode): void => {
            const spec = findStringProp(node, "name")
            // A missing name is not a wrong name: state that has never been set
            // reads as nothing drawn, and this is the same case.
            if (spec.length === 0) {
                return
            }
            const path = resolveIconPath(spec)
            if (path === undefined) {
                Text(unknownIconText(spec))
                return
            }
            // IconByPathSVG applies `size` last, inside its own content closure, so
            // the glyph cannot be stretched by the parent; it also names the node
            // "Icon <Name>" in the semantics tree. It carries no themed foreground,
            // so the color is always passed explicitly here.
            IconByPathSVG(findIconSize(node), path, {
                foreground: resolveIconColor(node, AmbientTheme().colors, themedMode()) ?? AmbientTheme().colors.foreground.level2,
            })
        }))
}

/**
 * The content of a button that carries an icon. A button paints its label with
 * the component's foreground — white on the filled button the language always
 * renders — so the glyph has to match it, or it reads as a gray smudge on the
 * fill.
 */
@memo
function ButtonIconRow(node: RenderNode, path: string | undefined, spec: string, label: string,
    foreground: Color): void {
    // Wrapped on both axes: the unset policy is Stretched, which would make the
    // row fill the button's content box rather than size to the glyph and label.
    Row({
        contentGap: BUTTON_ICON_GAP,
        contentAlignment: Alignment.StartCenter,
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        if (path === undefined) {
            // The placeholder takes the icon slot so it cannot overflow the pill.
            Text(unknownIconText(spec), { fontSize: 12, color: foreground })
        } else {
            // `path` is asserted: the narrowing above survives into the closure
            // in source but not through codegen, so the `!` is what compiles.
            // @SuppressWarnings("redundant-non-null-assertion")
            IconByPathSVG(BUTTON_ICON_SIZE, path!, { foreground: foreground })
        }
        if (label.length > 0) {
            // The label takes the button's own ink — the same colour the glyph
            // draws with — or it falls through the Row (a `Container` themed with
            // foreground.level1) and reads dark instead of onPrimary.
            const labelStyle: TextStyle = { fontSize: BUTTON_LABEL_FONT_SIZE, color: foreground }
            Text(label, ThemeStyle('Button', 'Text') as TextStyle) {
                UseStyle(labelStyle)
                UseTextOptions(labelStyle)
            }
        }
    }
}

/**
 * The accent of the first `ui.Theme(accent:)` node in a rendered tree, or
 * undefined when the program carries none. Its presence is the improvement-mode
 * marker: the improvement pass wraps the root in exactly one such node, and a
 * fresh (default) program has none, so the render mode is intrinsic to the source.
 */
function findThemeAccent(nodes: RenderNode[]): Color | undefined {
    for (let i = 0; i < nodes.length; i++) {
        const node = nodes[i]
        if (node.component === "Theme") {
            const accent = findColorProp(node, "accent")
            if (accent !== undefined) {
                return accent
            }
        }
        const child = findThemeAccent(node.children)
        if (child !== undefined) {
            return child
        }
    }
    return undefined
}

/**
 * Renders the root view of a parsed program against the ambient deal-ui
 * runtime. Must be called inside a [provideDealUiRuntime] scope.
 *
 * The mode is decided by the program itself: a `ui.Theme(accent:)` node (written
 * only by the improvement pass) flips the surface into M3 mode — the page chrome
 * and the whole tree are themed from the accent, and explicit chromatic colours
 * are snapped onto the theme's hue families. Without that node the surface
 * renders the plain default blue theme, ignoring theming and the remap entirely.
 */
@memo
export function DealUiSurface(program: ViewProgram, rootName: string, dark: boolean): void {
    const runtime = currentDealUiRuntime()
    // One evaluation discovers the mode before the theme scope opens; the tree is
    // evaluated again inside the scope, where the state read is reactive, so a
    // program swap or a dispatched action recomposes the render. The extra walk
    // is cheap next to a render pass and keeps the seed lookup off the memo path.
    const seed: Color | undefined = findThemeAccent(
        evaluateProgram(program, rootName, runtime.state.value, runtime.dispatch))
    gThemed = seed !== undefined
    const model = runtime.model.value
    let theme: Theme
    if (seed === undefined) {
        theme = dark ? DealUiDarkTheme : DealUiTheme
    } else {
        theme = themeFromAccent(seed, dark, model)
    }
    withTheme(theme) {
        // The view scrolls, and its bar is a sibling of the content — so the two
        // are placed by a Box rather than a Column: a Column puts the bar on the
        // next row and gives it half the window, which is why this surface had
        // none. The bar is not decoration. A view may hold an Input, which claims
        // the drag the way any text field does, and then the bar is the only way
        // down the screen.
        const surfaceScroll = rememberScrollAdapter()
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Scrollable(surfaceScroll, {
                orientation: Orientation.Vertical,
                heightPolicy: SizePolicy.Stretched,
                widthPolicy: SizePolicy.Stretched,
                contentAlignment: Alignment.StartTop,
                backgroundColor: AmbientTheme().colors.background.primary,
            }) {
                Column({
                    contentAlignment: Alignment.LeftTop,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    padding: indents(24),
                    // The default text colour, inherited down the tree; a Card
                    // sets its own `foreground` (e.g. `inverse`) to flip its text.
                    foreground: AmbientTheme().colors.foreground.level1,
                }) {
                    UseComponentInfo({ name: "DealUiSurface", properties: surfaceIdProps() })
                    // Reactive: reading the state here — not just in the seed walk
                    // above — is what makes this subtree recompose when a program
                    // is rendered or an action changes state.
                    const tree = runtime.state.value
                    renderChildren(evaluateProgram(program, rootName, tree, runtime.dispatch))
                }
            }
            // The theme sizes it: `DealUiScrollBar` is where this surface's bar is
            // wide enough to catch with a pointer.
            ScrollBar(surfaceScroll, Orientation.Vertical, { displayMode: ScrollBarDisplayMode.On })
        }
    }
}

@memo
function renderChildren(children: RenderNode[]): void {
    // Two siblings may carry the same key — repeated Card blocks in a generated
    // view do — and identical identities make RepeatByArray reuse one node for
    // both slots, which shows up as the later card losing its text rather than
    // going missing. Suffix the 2nd+ occurrence within the sibling group, the
    // way the aesthetics walker disambiguates sibling ids.
    const seen = new Map<string, int>()
    RepeatByArray(children,
        (child: RenderNode, index: int): int => childKey(child, index, seen),
        (child: RenderNode, index: int): void => {
            renderNode(child)
        })
}

/** Stable identity for one child: its key when it has a unique one, else its position. */
function childKey(child: RenderNode, index: int, seen: Map<string, int>): int {
    if (child.key.length === 0) {
        return index
    }
    const previous = seen.get(child.key)
    const occurrence = previous === undefined ? 1 : previous + 1
    seen.set(child.key, occurrence)
    const unique = occurrence === 1 ? child.key : child.key + "#" + occurrence.toString()
    return hashString(unique)
}

@memo
function renderNode(node: RenderNode): void {
    if (node.component.length === 0) {
        renderChildren(node.children)
        return
    }
    const registry = currentDealUiRuntime().registry
    const descriptor = registry.get(node.component)
    if (descriptor === undefined) {
        Text("(unknown component: " + node.component + ")")
        return
    }
    const resolved = descriptor
    resolved.renderFunction(node, node.children.length > 0
        ? @memo () => { renderChildren(node.children) }
        : undefined)
}

// --- Prop access ---

function findStringProp(node: RenderNode, name: string): string {
    for (let i = 0; i < node.props.length; i++) {
        if (node.props[i].name === name) {
            return node.props[i].stringValue
        }
    }
    return ""
}

/**
 * Whether a prop is set and true. A prop the runtime sent as something other than a
 * boolean is *not* true — a state path that resolved to a string is a screen with a
 * mistake in it, and the control's job is to draw itself rather than to guess.
 */
function findBoolProp(node: RenderNode, name: string): boolean {
    for (let i = 0; i < node.props.length; i++) {
        const prop = node.props[i]
        if (prop.name === name) {
            return prop.kind === PropKind.Bool && prop.boolValue
        }
    }
    return false
}

function findLongProp(node: RenderNode, name: string): long {
    for (let i = 0; i < node.props.length; i++) {
        if (node.props[i].name === name) {
            return node.props[i].longValue
        }
    }
    return 0
}

/**
 * A stack's gap, defaulting to the theme's smallest step when the prop is absent
 * or is not a number — which is also what a nonsense `spacing` gets, where the
 * old reader returned whatever a non-numeric prop happened to hold.
 */
function findSpacing(node: RenderNode): double {
    const value = findLengthProp(node, "spacing")
    return value !== undefined ? value : 8
}

// Pack tokens resolved at the theme level: a `spacing` prop carries the token
// name (`spaceMd`), and the renderer maps it to a concrete value here.
// The theme steps the aesthetics rules snap to
// (AestheticThresholds.DEFAULT_SPACING_STEPS = 4, 8, 12, 16, 24, 32). spaceXs and
// spaceMd keep the values every existing example was laid out and scored with;
// the rest are here so a `spacing-on-grid` directive naming 12, 24 or 32 has a
// token to land on. 4 is reachable as a raw `spacing: 4`.
function resolveSpacingToken(name: string): double {
    if (name === "spaceXs") {
        return 8
    }
    if (name === "spaceSm") {
        return 12
    }
    if (name === "spaceMd") {
        return 16
    }
    if (name === "spaceLg") {
        return 24
    }
    if (name === "spaceXl") {
        return 32
    }
    return 8
}

function findActionProp(node: RenderNode, name: string): ((payload: Value | undefined) => void) | undefined {
    for (let i = 0; i < node.props.length; i++) {
        const prop = node.props[i]
        if (prop.name === name && prop.kind === PropKind.Action) {
            return prop.invoke
        }
    }
    return undefined
}

function findPayloadValue(node: RenderNode): Value | undefined {
    for (let i = 0; i < node.props.length; i++) {
        const prop = node.props[i]
        if (prop.name === "actionPayload") {
            if (prop.kind === PropKind.IntValue) {
                return Value.ofInt(prop.longValue)
            }
            if (prop.kind === PropKind.StringValue) {
                return Value.ofString(prop.stringValue)
            }
            if (prop.kind === PropKind.Bool) {
                return Value.ofBool(prop.boolValue)
            }
            return undefined
        }
    }
    return undefined
}


// --- Attributes ---
//
// Every reader below accepts both numeric literal kinds. findLongProp does not:
// it reads only `longValue`, so a DoubleValue prop reads as 0 — which is how a
// `ui.IntText(value: state.total + 0.5)` comes out as "0".

/** A numeric prop of either literal kind; undefined when absent or not a number. */
function findNumberProp(node: RenderNode, name: string): double | undefined {
    for (let i = 0; i < node.props.length; i++) {
        const prop = node.props[i]
        if (prop.name === name) {
            if (prop.kind === PropKind.IntValue) {
                return prop.longValue.toDouble()
            }
            if (prop.kind === PropKind.DoubleValue) {
                return prop.doubleValue
            }
            return undefined
        }
    }
    return undefined
}

/**
 * A length prop: a raw number of pixels, or a spacing token (`ui.spaceLg`).
 * A token arrives as PropKind.Token, which findNumberProp reads as undefined —
 * so without this a `padding: ui.spaceLg` is silently no padding at all.
 */
function findLengthProp(node: RenderNode, name: string): double | undefined {
    for (let i = 0; i < node.props.length; i++) {
        const prop = node.props[i]
        if (prop.name === name) {
            if (prop.kind === PropKind.Token) {
                return resolveSpacingToken(prop.stringValue)
            }
            if (prop.kind === PropKind.IntValue) {
                return prop.longValue.toDouble()
            }
            if (prop.kind === PropKind.DoubleValue) {
                return prop.doubleValue
            }
            return undefined
        }
    }
    return undefined
}

/** A colour prop written as a string; undefined when absent or unparseable. */
function findColorProp(node: RenderNode, name: string): Color | undefined {
    return parseColorOrUndefined(findStringProp(node, name))
}

/** The `align` prop, which names a horizontal placement. */
function findHorizontalAlignment(node: RenderNode): HorizontalAlignment | undefined {
    const spec = findStringProp(node, "align")
    if (spec === "start") {
        return HorizontalAlignment.Left
    }
    if (spec === "center") {
        return HorizontalAlignment.Center
    }
    if (spec === "end") {
        return HorizontalAlignment.Right
    }
    return undefined
}

/** The `valign` prop, which names a vertical placement. */
function findVerticalAlignment(node: RenderNode): VerticalAlignment | undefined {
    const spec = findStringProp(node, "valign")
    if (spec === "top") {
        return VerticalAlignment.Top
    }
    if (spec === "center") {
        return VerticalAlignment.Center
    }
    if (spec === "bottom") {
        return VerticalAlignment.Bottom
    }
    return undefined
}

/**
 * The style of a vertical or horizontal stack. Unchanged from the hardcoded
 * LeftTop when neither axis is named, so a view that says nothing lays out
 * exactly as it did before these attributes existed.
 */
function flowStyleOf(node: RenderNode, defaultAlignment: Alignment, widthPolicy: SizePolicy): OrientedFlowStyle {
    const style: OrientedFlowStyle = {
        contentGap: findSpacing(node),
        widthPolicy: widthPolicy,
        heightPolicy: SizePolicy.Wrapped,
    }
    const horizontal = findHorizontalAlignment(node)
    const vertical = findVerticalAlignment(node)
    if (horizontal === undefined && vertical === undefined) {
        style.contentAlignment = defaultAlignment
    } else {
        if (horizontal !== undefined) {
            style.contentHorizontalAlignment = horizontal
        }
        if (vertical !== undefined) {
            style.contentVerticalAlignment = vertical
        }
    }
    const padding = findLengthProp(node, "padding")
    if (padding !== undefined) {
        style.padding = indents(padding)
    }
    // The share of a row's free width this child takes. Without it a Column
    // inside a Row is Stretched and competes for the whole main axis, which is
    // how a row of "text column + buttons" ends up with the column at zero width
    // and every word on its own line.
    const weight = findNumberProp(node, "flowWeight")
    if (weight !== undefined && weight > 0) {
        style.flowWeight = weight
    }
    const hatch = parseStyleProp(findStringProp(node, "style"))
    applyBoxStyle(style, hatch, true)
    return style
}

/** A column fills the cross axis; the page root is always one. */
function columnStyleOf(node: RenderNode): OrientedFlowStyle {
    return flowStyleOf(node, Alignment.LeftTop, SizePolicy.Stretched)
}

/**
 * A row is the transpose of a column: it fills the width and sizes to content
 * vertically, so `flowWeight` and stretched gaps still have free space to work
 * in. Its default content alignment centres a glyph against its label, which is
 * what every icon-and-label row wants.
 */
function rowStyleOf(node: RenderNode): OrientedFlowStyle {
    return flowStyleOf(node, Alignment.StartCenter, SizePolicy.Stretched)
}

function cardStyleOf(node: RenderNode, colors: Colors): CardStyle {
    const style: CardStyle = {
        alignment: Alignment.LeftTop,
        widthPolicy: SizePolicy.Stretched,
    }
    const padding = findLengthProp(node, "padding")
    if (padding !== undefined) {
        style.padding = indents(padding)
    }
    applyCardKind(style, findStringProp(node, "kind"), colors)
    // On a Card `color` is the surface behind the content, matching Style's own
    // naming; on a Text it is the colour of the letters. Each documents its own.
    // It is applied after the kind, so an explicit colour beats a kind's surface.
    const background = findColorProp(node, "color")
    if (background !== undefined) {
        style.backgroundColor = background
        style.gradient = cardGradientOf(background)
    }
    applyBoxStyle(style, parseStyleProp(findStringProp(node, "style")), true)
    return style
}

// The M3 card family as a `kind` prop: the three structural types (elevated,
// filled, outlined) plus the tonal roles. Every non-elevated kind clears the
// theme's shadow explicitly — the Card applies the theme style first, so a flat
// card would otherwise keep the floating shadow. `Shadow` has no "none" value,
// so a transparent blur stands in; its radius must stay non-zero because Skia's
// MakeBlur returns null for sigma 0 and a null mask filter crashes the painter.
// Every card is a subtle diagonal gradient, not a flat fill: the role colour at
// the top-left easing to the same hue a few tones away at the bottom-right. A
// light surface deepens, a dark one lifts, so the sheen stays inside the card's
// own hue and never washes out its text. The semantics tree keeps reporting the
// flat role colour as the background; only the raster differs.
const CARD_GRADIENT_ANGLE: double = 135.0
const CARD_GRADIENT_DELTA: double = 5.0

function cardGradientOf(base: Color): Gradient {
    const tone = colorToTone(base)
    const edgeTone = tone >= 50.0 ? tone - CARD_GRADIENT_DELTA : tone + CARD_GRADIENT_DELTA
    return LinearGradient.makeForAngle(CARD_GRADIENT_ANGLE, [base, atTone(base, edgeTone)])
}

function applyCardKind(style: CardStyle, kind: string, colors: Colors): void {
    if (kind === "filled") {
        style.backgroundColor = colors.background.secondary
        style.gradient = cardGradientOf(colors.background.secondary)
        style.shadow = shadowBlur(new Point(0, 0), 1, Color.Transparent)
        return
    }
    if (kind === "outlined") {
        style.backgroundColor = colors.background.surface
        style.gradient = cardGradientOf(colors.background.surface)
        style.stroke = stroke(1, colors.accent.outlineVariant)
        style.shadow = shadowBlur(new Point(0, 0), 1, Color.Transparent)
        return
    }
    if (kind === "primary") {
        style.backgroundColor = colors.container.primary
        style.gradient = cardGradientOf(colors.container.primary)
        style.shadow = shadowBlur(new Point(0, 0), 1, Color.Transparent)
        return
    }
    if (kind === "secondary") {
        style.backgroundColor = colors.container.secondary
        style.gradient = cardGradientOf(colors.container.secondary)
        style.shadow = shadowBlur(new Point(0, 0), 1, Color.Transparent)
        return
    }
    if (kind === "tertiary") {
        style.backgroundColor = colors.container.tertiary
        style.gradient = cardGradientOf(colors.container.tertiary)
        style.shadow = shadowBlur(new Point(0, 0), 1, Color.Transparent)
        return
    }
    if (kind === "inverse") {
        style.backgroundColor = colors.inverse.surface
        style.gradient = cardGradientOf(colors.inverse.surface)
        style.foreground = colors.inverse.onSurface
        style.shadow = shadowBlur(new Point(0, 0), 1, Color.Transparent)
        return
    }
    // "elevated" (and anything unrecognised) keeps the theme's surface + shadow.
    style.gradient = cardGradientOf(colors.background.surface)
}

// A gray text colour is an emphasis level, not a hue: the models that author
// .dealui write #6B7280 for a muted label and #1A1A1A for primary ink, and both
// are shades the dark theme must flip or they vanish into the dark page. An
// achromatic literal is therefore resolved onto the theme's foreground ramp
// (which flips with brightness). A chromatic one is a real hue: in improvement
// mode (`themed`) it is snapped to the nearest theme family instead of passing
// through beside the seed; in the plain default mode it passes through verbatim,
// because there is no per-program theme to harmonise with. The threshold matches
// demo/dealui-skill.ets's GRAY_TOLERANCE.
const GRAY_TOLERANCE: int = 32

function isGray(color: Color): boolean {
    const max = Math.max(color.red, Math.max(color.green, color.blue))
    const min = Math.min(color.red, Math.min(color.green, color.blue))
    return max - min <= GRAY_TOLERANCE
}

// Near-white ink is the one gray left alone: it sits on a saturated surface (a
// card the author painted with `color`), and that surface's literal does not
// move when the theme flips, so its ink must not either.
function resolveTextColor(color: Color, colors: Colors, themed: boolean): Color {
    if (!isGray(color)) {
        return themed ? snapToThemeHue(color, colors) : color
    }
    const tone = colorToTone(color)
    if (tone > 90.0) {
        return color
    }
    if (tone < 25.0) {
        return colors.foreground.level1
    }
    if (tone < 50.0) {
        // The muted band is the M3 "onSurfaceVariant" tone — a solid colour, not
        // the 60%-alpha onSurface the legacy ramp used. The alpha ramp lands at
        // ~4.3:1 in light mode, just under AA; onSurfaceVariant clears it.
        return colors.text.body
    }
    if (tone < 75.0) {
        return colors.foreground.level3
    }
    return colors.foreground.level4
}

/**
 * A text node's style, or undefined when the view set nothing. The undefined
 * matters: `Text` takes a different path when its style is absent, so returning
 * an empty object here would add a style application to every text node of every
 * view that never asked for one.
 */
function textStyleOf(node: RenderNode, colors: Colors, themed: boolean): TextStyle | undefined {
    const style: TextStyle = {}
    let used = false

    const color = findColorProp(node, "color")
    if (color !== undefined) {
        style.foreground = resolveTextColor(color, colors, themed)
        used = true
    }
    const fontSize = findNumberProp(node, "fontSize")
    if (fontSize !== undefined) {
        style.fontSize = fontSize
        used = true
    }
    const fontWeight = findNumberProp(node, "fontWeight")
    if (fontWeight !== undefined) {
        style.fontStyle = FontStyle.make(fontWeight.toInt())
        used = true
    }
    const letterSpacing = findNumberProp(node, "letterSpacing")
    if (letterSpacing !== undefined) {
        style.letterSpacing = letterSpacing
        used = true
    }
    const align = findStringProp(node, "align")
    if (align === "start") {
        style.textAlign = TextAlignment.Start
        used = true
    } else if (align === "center") {
        style.textAlign = TextAlignment.Center
        used = true
    } else if (align === "end") {
        style.textAlign = TextAlignment.End
        used = true
    }

    // Box keys are legal on a text (padding, width, a line cap) but the fill is
    // not: on a Text the single colour slot paints the glyphs.
    const hatch = parseStyleProp(findStringProp(node, "style"))
    if (hasBoxKeys(hatch) || hasTextKeys(hatch)) {
        applyBoxStyle(style, hatch, false)
        applyTextStyle(style, hatch)
        used = true
    }

    return used ? style : undefined
}

/** The button variant a view asked for; filled is what every button was before. */
function buttonViewOf(node: RenderNode): ButtonViewType {
    const spec = findStringProp(node, "variant")
    if (spec === "outlined") {
        return ButtonViewType.Outlined
    }
    if (spec === "text") {
        return ButtonViewType.Empty
    }
    return ButtonViewType.Filled
}

/**
 * The ink a button variant draws its label with. The framework resolves the
 * auto-generated label per variant — Filled inherits `foreground.button` (the
 * onPrimary), Outlined and Empty use `base.primary` — and the hand-built icon
 * row's glyph must follow the same rule, or an outlined button's icon reads a
 * different colour to the word beside it.
 */
@memo
function buttonInkOf(node: RenderNode): Color {
    const view = buttonViewOf(node)
    const inner = view === ButtonViewType.Filled
        ? "Filled"
        : view === ButtonViewType.Outlined ? "Outlined" : "Empty"
    return ThemeStyle('Button', inner).foreground
        ?? ThemeStyle('Button').foreground
        ?? AmbientTheme().colors.foreground.button
}

function buttonStyleOf(node: RenderNode, invoke: ((payload: Value | undefined) => void) | undefined): ButtonStyle {
    const style: ButtonStyle = {
        onClick: buttonOnClick(invoke, findPayloadValue(node)),
        horizontalAlignment: HorizontalAlignment.Left,
        buttonCorners: ButtonCornersType.Full,
        buttonView: buttonViewOf(node),
        shadow: shadowBlur(new Point(0, 0), 12, Color.rgb(0, 0, 0).withAlpha(55)),
        textStyle: { fontSize: BUTTON_LABEL_FONT_SIZE } as TextStyle,
    }
    const width = findNumberProp(node, "width")
    if (width !== undefined) {
        style.width = width
    }
    // A height matters wherever content appears *after* the first frame — a game
    // cell, a counter, a status tile. A control sized by its content grows when the
    // content arrives, so a board built from content-sized cells re-lays itself on
    // every move; a fixed height is what makes the grid hold still.
    const height = findNumberProp(node, "height")
    if (height !== undefined) {
        style.height = height
    }
    applyBoxStyle(style, parseStyleProp(findStringProp(node, "style")), true)
    return style
}

/** A whole number rendered as text, accepting a double-valued count too. */
function intTextValue(node: RenderNode): string {
    for (let i = 0; i < node.props.length; i++) {
        const prop = node.props[i]
        if (prop.name === "value") {
            if (prop.kind === PropKind.IntValue) {
                return prop.longValue.toString()
            }
            if (prop.kind === PropKind.DoubleValue) {
                return prop.doubleValue.toString()
            }
            return "0"
        }
    }
    return "0"
}

/**
 * An icon's edge length in pixels. Like [findSpacing] this accepts either numeric
 * literal kind — a `size: 22.5` prop is a DoubleValue and would read as 0 through
 * [findLongProp]. Anything absent, non-numeric or non-positive falls back to the
 * default, because a zero-size icon measures nothing and reads as a broken screen
 * rather than as a missing prop.
 */
function findIconSize(node: RenderNode): int {
    for (let i = 0; i < node.props.length; i++) {
        const prop = node.props[i]
        if (prop.name === "size") {
            if (prop.kind === PropKind.IntValue) {
                return prop.longValue > 0 ? prop.longValue.toInt() : DEFAULT_ICON_SIZE
            }
            if (prop.kind === PropKind.DoubleValue) {
                return prop.doubleValue > 0 ? prop.doubleValue.toInt() : DEFAULT_ICON_SIZE
            }
            return DEFAULT_ICON_SIZE
        }
    }
    return DEFAULT_ICON_SIZE
}

/**
 * An explicit icon color, or undefined for the theme's. The empty string is
 * checked before parsing: [findStringProp] returns "" for a missing prop, and
 * [Color.parseSafely] logs a warning for every string it cannot read — without
 * this guard every icon would warn on every render.
 */
function findIconColor(node: RenderNode): Color | undefined {
    return parseColorOrUndefined(findStringProp(node, "color"))
}

/** An explicit icon colour, remapped to the theme exactly like a text colour. */
function resolveIconColor(node: RenderNode, colors: Colors, themed: boolean): Color | undefined {
    const color = findIconColor(node)
    if (color === undefined) {
        return undefined
    }
    return resolveTextColor(color, colors, themed)
}

function buttonOnClick(invoke: ((payload: Value | undefined) => void) | undefined, payload: Value | undefined): ((event: PointerEvent) => void) | undefined {
    if (invoke === undefined) {
        return undefined
    }
    const action = invoke
    return (event: PointerEvent): void => {
        action(payload)
    }
}

function submitOnValue(invoke: ((payload: Value | undefined) => void) | undefined): ((value: string) => void) | undefined {
    if (invoke === undefined) {
        return undefined
    }
    const action = invoke
    return (value: string): void => {
        action(Value.ofString(value))
    }
}

function inputOnValueCommitted(
    onSubmit: ((payload: Value | undefined) => void) | undefined,
    onBlur: ((payload: Value | undefined) => void) | undefined
): (value: string, reason: TextCommitReason) => void {
    return (value: string): void => {
        if (onSubmit !== undefined) {
            onSubmit(Value.ofString(value))
        }
        if (onBlur !== undefined) {
            onBlur(undefined)
        }
    }
}

function hashString(value: string): int {
    let hash: int = 5381
    for (let i = 0; i < value.length; i++) {
        hash = (hash * 33) ^ value.charCodeAt(i)
    }
    return hash
}

/** Property bag the aesthetics walker reads as the component id. */
function surfaceIdProps(): Map<string, string> {
    const props = new Map<string, string>()
    props.set("a2uiId", DEAL_UI_SURFACE_ID)
    return props
}
