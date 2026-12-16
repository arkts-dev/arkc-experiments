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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    ReadableState,
    contextLocal,
    contextLocalScope,
    contextLocalValue,
} from "arkui.incremental.runtime"
import {
    Pair
} from "arktsx.graphics"
import {
    Colors,
    DarkThemeColors,
    LightThemeColors
} from "./colors"
import {
    Shapes
} from "./shapes"
import {
    ThemeSpacing,
    ThemePadding,
    ThemeShadows,
    ThemeStroke
} from "./borders"
import {
    Styles,
    ThemeStylesBuildersBase
} from "./styles"
import {
    Style,
    appendDefinedStyle
} from "../components"
import {
    InternalNamedStates
} from "../utils/names"
import {
    Typography
} from "./typography"
export { OhosThemeLight, OhosThemeDark, withOhosLightTheme, withOhosDarkTheme, withOhosTheme, createOhosTheme } from './ohos-theme.ets'
/*
A function that builds a [Style] from a theme description. Used in custom
[Theme] configuration to define component styles that react to theming.

See also: [StyleBuilder], [Theme.setStyle]
*/
export type StyleMaker = (
    description: ThemeDescription,
    isDark: boolean
) => Style

/*
A named [StyleMaker] pair. Associates a component name (e.g. "Button", "Text")
with a style-builder function. Used in [Theme] constructor to register
custom component styles.

See also: [StyleMaker], [Theme]
*/
export type StyleBuilder = Pair<string, StyleMaker>

/*
A bundle of visual attributes that define a theme's look: [Colors],
[Shapes], [Typography], spacing, padding, shadows, and strokes.

Create one and pass it to [Theme] to customize the appearance of all
themed components. All constructor arguments are optional — unset values
fall back to reasonable defaults.

```ets
// Create theme at module level (outside @memo)
const myTheme = new Theme(new ThemeDescription(
  new Colors(Color.Blue)  // only override colors, keep defaults for rest
))
```

See also: [Theme], [Colors], [Shapes], [Typography]
*/
export class ThemeDescription {
    get colors(): Colors {
        return this._colors
    }
    get shapes(): Shapes {
        return this._shapes
    }
    get typography(): Typography {
        return this._typography
    }
    get spacing(): ThemeSpacing {
        return this._spacing
    }
    get padding(): ThemePadding {
        return this._padding
    }
    get shadows(): ThemeShadows {
        return this._shadows
    }
    get strokes(): ThemeStroke {
        return this._strokes
    }

    set colors(value: Colors) {
        this._colors = value
    }
    set shapes(value: Shapes) {
        this._shapes = value
    }
    set typography(value: Typography) {
        this._typography = value
    }
    set spacing(value: ThemeSpacing) {
        this._spacing = value
    }
    set padding(value: ThemePadding) {
        this._padding = value
    }
    set shadows(value: ThemeShadows) {
        this._shadows = value
    }
    set strokes(value: ThemeStroke) {
        this._strokes = value
    }

    private _colors: Colors
    private _shapes: Shapes
    private _typography: Typography
    private _spacing: ThemeSpacing
    private _padding: ThemePadding
    private _shadows: ThemeShadows
    private _strokes: ThemeStroke

    constructor(
        colors: Colors = new Colors(),
        typography: Typography = new Typography(),
        shapes: Shapes = new Shapes(),
        spacing: ThemeSpacing = new ThemeSpacing(),
        padding: ThemePadding = new ThemePadding(),
        shadows: ThemeShadows = new ThemeShadows(),
        strokes: ThemeStroke = new ThemeStroke()
    ) {
        this._colors = colors
        this._typography = typography
        this._shapes = shapes
        this._spacing = spacing
        this._padding = padding
        this._shadows = shadows
        this._strokes = strokes
    }
}

/*
A theme that controls the visual appearance of themed components.

[Theme] resolves styles through `ThemeStyle("ComponentName")` calls.
Components like [Button] use it to look up their default colors, sizing,
and padding. Use [withTheme] to apply a theme to a subtree.

Built-in themes: [LightTheme], [DarkTheme], [SystemTheme].

```ets
// Define theme at module level (outside @memo)
const myColors = new Colors(Color.create(0xFF6200EE))
const myTheme = new Theme(new ThemeDescription(myColors))

@memo
function MyApp(context: ApplicationContext) {
  withTheme(myTheme) {
    // All themed components in this tree use myTheme
    Button({ text: "Themed Button" })
  }
}
```

See also: [ThemeDescription], [Colors], [withTheme], [LightTheme]
*/
export class Theme {
    styleOf(componentName: string): Style {
        if (this.styles.has(componentName)) {
            return this.styles.get(componentName)
        } else {
            if (this._styleBuilders.has(componentName)) {
                let generator: StyleMaker = this._styleBuilders.get(componentName)!
                return this.styles.set(componentName, generator(
                    this._description,
                    this.isDark
                )).get(componentName)
            } else {
                return {} as Style
            }
        }
    }

    setStyle(key: string, styleBuilder: StyleMaker): this {
        this._styleBuilders.set(key, styleBuilder)
        this._styles.remove(key)
        return this
    }

    setStyles(styleBuilders: Array<StyleBuilder>): void {
        for (let builder of styleBuilders) {
            this.setStyle(builder.first, builder.second)
        }
    }

    withColors(colors: Colors): this {
        this._description.colors = colors
        // todo: recalculate styles?
        return this
    }
    withShapes(shapes: Shapes): this {
        this._description.shapes = shapes
        // todo: recalculate styles?
        return this
    }
    withTypography(typography: Typography): this {
        this._description.typography = typography
        // Drop cached component styles so style makers re-read the description.
        this._styles.clear()
        return this
    }
    withSpacing(spacing: ThemeSpacing): this {
        this._description.spacing = spacing
        // todo: recalculate styles?
        return this
    }
    withPadding(padding: ThemePadding): this {
        this._description.padding = padding
        // todo: recalculate styles?
        return this
    }
    withShadows(shadows: ThemeShadows): this {
        this._description.shadows = shadows
        // todo: recalculate styles?
        return this
    }
    withStrokes(strokes: ThemeStroke): this {
        this._description.strokes = strokes
        // todo: recalculate styles?
        return this
    }

    /**
     * A copy of this theme at another type scale and spacing. Colours, shapes,
     * shadows and strokes carry over, and so do the registered style builders --
     * the copy resolves the same component styles as the original, which is what
     * makes this a *density* projection rather than a second theme.
     *
     * The `with*` methods above mutate in place; this one does not. That
     * matters because module-level themes (`BILLBOARD_THEME`, preso's named
     * decks) are shared: mutating one to re-project it would silently restyle
     * every other consumer.
     */
    copyWithTypeAndSpacing(typography: Typography, spacing: ThemeSpacing): Theme {
        const description = new ThemeDescription(
            this._description.colors,
            typography,
            this._description.shapes,
            spacing,
            this._description.padding,
            this._description.shadows,
            this._description.strokes,
        )
        const copy = new Theme(description, this._isDark)
        // Copied, not shared: `setStyle` on either theme must not reach the other.
        copy._styleBuilders = new Map<string, StyleMaker>(this._styleBuilders)
        return copy
    }

    get styles(): Styles {
        return this._styles
    }
    get colors(): Colors {
        return this._description.colors
    }
    get shapes(): Shapes {
        return this._description.shapes
    }
    get typography(): Typography {
        return this._description.typography
    }
    get isDark(): boolean {
        return this._isDark
    }
    get padding(): ThemePadding {
        return this._description.padding
    }
    get spacing(): ThemeSpacing {
        return this._description.spacing
    }
    get shadows(): ThemeShadows {
        return this._description.shadows
    }
    get strokes(): ThemeStroke {
        return this._description.strokes
    }

    private _description: ThemeDescription
    private _isDark: boolean
    private _styleBuilders: Map<string, StyleMaker>
    private _styles: Styles

    constructor(
        description: ThemeDescription = new ThemeDescription(),
        isDark: boolean = false,
        styleBuilders?: Array<StyleBuilder>
    ) {
        this._description = description
        this._isDark = isDark

        this._styleBuilders = new Map<string, StyleMaker>()
        this._styles = new Styles()
        this.setStyles(ThemeStylesBuildersBase)
        if (styleBuilders !== undefined) {
            this.setStyles(styleBuilders)
        }
    }
}

export const ClassicThemeLight: Theme = new Theme(
    new ThemeDescription(LightThemeColors), false
)

export const ClassicThemeDark: Theme = new Theme(
    new ThemeDescription(DarkThemeColors), true
)

/** @deprecated Use {@link ClassicThemeLight} instead. */
export const LightTheme: Theme = ClassicThemeLight
/** @deprecated Use {@link ClassicThemeDark} instead. */
export const DarkTheme: Theme = ClassicThemeDark

/**
 * The current system-wide default theme.
 *
 * Initialized to ClassicThemeLight. When ohos-theme.ets loads, it calls
 * setSystemTheme(OhosThemeLight) to promote the OHOS theme as the default.
 *
 * This is a module-level mutable variable — justified because:
 * 1. The system theme is process-wide singleton state by design (one default
 *    theme per app instance). Instance-scoped is impossible — the theme must
 *    be available before any Window or ComponentNode exists.
 * 2. Only mutated by setSystemTheme(), which is called exactly once during
 *    module initialization (ohos-theme.ets import). Never mutated after init.
 * 3. ArkTS has no mutable-static-field support for exported values, and the
 *    contextLocal infrastructure provides per-subtree overrides, not a global
 *    default — so a module-level variable is the only mechanism for a global
 *    system-wide default theme.
 *
 * Components should use AmbientTheme() or withSystemTheme() to read the
 * current theme reactively. Direct use of SystemTheme is for early-consumer
 * code that runs before the full theme infrastructure is available.
 */
export let SystemTheme: Theme = ClassicThemeLight

export function setSystemTheme(theme: Theme): void {
    SystemTheme = theme
}

/*
Applies the given [Theme] to all themed components in the content subtree.

Scopes the theme to the wrapped UI tree. Components inside use
`ThemeStyle(...)` to resolve their styles from this theme. Nesting is
supported — inner [withTheme] calls override outer ones.

```ets
withTheme(DarkTheme) {
  // Everything here uses DarkTheme
  Column() {
    Text("Dark Themed")
    Button({ text: "OK" })  // uses dark colors
  }
}
```

Use [withLightTheme] for the light theme or create a custom [Theme] at
module level with custom [Colors] via [ThemeDescription].

See also: [Theme], [withLightTheme], [LightTheme], [DarkTheme]
*/
@memo
export function withTheme(
    theme: Theme,
    @memo
    content: () => void
): void {
    contextLocalScope(InternalNamedStates.THEME, theme, content)
}

@memo
export function withLightTheme(
    @memo
    content: () => void
): void {
    withTheme(ClassicThemeLight, content)
}

@memo
export function withDarkTheme(
    @memo
    content: () => void
): void {
    withTheme(ClassicThemeDark, content)
}

@memo
export function withClassicLightTheme(
    @memo
    content: () => void
): void {
    withTheme(ClassicThemeLight, content)
}

@memo
export function withClassicDarkTheme(
    @memo
    content: () => void
): void {
    withTheme(ClassicThemeDark, content)
}

@memo
export function withSystemTheme(
    @memo
    content: () => void
): void {
    // TODO: implement getting current system theme
    withTheme(SystemTheme, content)
}

@memo
export function AmbientTheme(): Theme {
    let ambientTheme = contextLocalValue<Theme>(InternalNamedStates.THEME)
    // @SuppressWarnings("constant-condition")
    if (ambientTheme === undefined) {
        throw new Error('[AmbientTheme] No Theme was created :(')
    }
    return ambientTheme
}

@memo
export function AmbientThemeState(): ReadableState<Theme>|undefined {
    return contextLocal<Theme>(InternalNamedStates.THEME)
}

@memo
export function ThemeStyle(component: string, subComponent?: string): Style {
    const style = AmbientTheme().styleOf(component)
    // @SuppressWarnings("redundant-non-null-assertion")
    return subComponent === undefined ? style : Styles.innerStyleOf(style, subComponent!)
}

export function ThemeStyleFrom(theme: Theme, component: string, subComponent?: string): Style {
    const style = theme.styles.get(component)
    // @SuppressWarnings("redundant-non-null-assertion")
    return subComponent === undefined ? style : Styles.innerStyleOf(style, subComponent!)
}

@memo
export function MergeStyles(...styles: (Style | undefined)[]): Style {
    const result: Style = {} as Style
    for (const style of styles) {
        if (style != undefined) appendDefinedStyle(result, style)
    }
    return result
}
