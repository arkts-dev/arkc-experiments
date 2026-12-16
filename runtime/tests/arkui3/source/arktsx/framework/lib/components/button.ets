/*
 * Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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
    constAnimation,
    linearTransition,
    periodicAnimationWithDelay,
    rememberAnimatedState,
    rememberAnimator,
    rememberMutableState,
} from 'arkui.incremental.runtime'
import {
    Component,
    UseStyle,
    UseComponentInfo,
    OnClick,
    OnPointerDown,
    OnPointerEnter,
    OnPointerLeave,
    OnPointerUp,
} from './component'
import { Style } from './style'
import { Text, TextStyle, UseTextOptions } from './text'
import {
    Color,
    lerpRGB,
    roundedCornersPct,
    stroke,
} from '../graphics'
import { SizePolicy, UseBoxLayout } from '../layout'
import { AmbientTheme, ThemeStyle } from '../theme'
import { isContextDisabled } from '../utils/disableable'
import { ambientHapticCenter } from '../haptics/context'
import { HapticScene } from '../haptics/hapticScene'

/*
Determines the visual style of a [Button]'s background.

[Filled]: solid background using theme's primary color. For primary actions.
[Outlined]: border-only, transparent background. For secondary actions.
[Empty]: no fill, no border — text-only with hover/press color feedback.
  Aliased as `Text` for agent compatibility.

Colors for each view type are resolved from the current [Theme] via
ThemeStyle("Button", "Filled") etc. Hovered/pressed states animate
with color interpolation automatically.

See also: [Button], [ButtonCornersType]
*/
export enum ButtonViewType {
    /** No fill, no border. Text-only with hover/press feedback. */
    Empty,
    /** Solid background fill. Uses the theme's primary color. */
    Filled,
    /** Border-only with transparent background. */
    Outlined,
    /** Alias for [Empty]. */
    Text = Empty,
}
/*
Controls how rounded a [Button]'s corners are.

[Full] (default): pill-shaped, 50% corner radius via `roundedCornersPct(50)`.
[Rounded]: moderate rounding from theme's ThemeStyle("Button", "Rounded").

For custom radii, set [Style.corners] directly and leave `buttonCorners` unset.
*/
export enum ButtonCornersType {
    /** Fully rounded — pill-shaped. */
    Full,
    /** Moderately rounded from theme. */
    Rounded,
}
/*
Controls the aspect ratio of a [Button].

[Rectangle] (default): width adapts to content. Suitable for text labels.
[Equal]: width equals height — forces a square. For icon-only buttons.

```ets
Button({
  width: 48, height: 48,
  buttonShape: ButtonShapeType.Equal,
  onClick: () => { togglePlay() }
}, () => { Text("▶", { fontSize: 24 }) })
```
*/
export enum ButtonShapeType {
    /** Width-driven layout. Adapts to content size. */
    Rectangle,
    /** Width equals height. Forces a square button. */
    Equal,
}

/*
Selects a preset size from the current [Theme].

[Small] (default): compact — for tabs, toolbars, inline controls.
[Large]: prominent — for call-to-action buttons.

Actual dimensions are resolved from `ThemeStyle("Button", "Small")` /
`ThemeStyle("Button", "Large")`. In the default theme, [Large] fixates
the button at roughly 50x50 device-independent pixels and this **overrides
[Style.minWidth] / [Style.minHeight]**. To get a different size, pass
explicit [Style.width] / [Style.height] (these take priority over the
theme preset), or pick [Small] which wraps to content width.

When combined with [ButtonShapeType.Equal], the larger of width/height
wins and the button becomes a square of that size.
*/
export enum ButtonSizeType {
    /** Compact size. Ideal for tab headers and inline controls. */
    Small,
    /** Large size. Ideal for primary call-to-action buttons. */
    Large,
}

/*
Options for configuring a [Button]'s auto-generated text label.

Mixed into [ButtonStyle]. When `text` is set, a [Text] component is
created automatically with theme-aware hover/press color transitions.
For rich content (icons, images), leave `text` unset and use the
content lambda of [Button] instead.

See also: [TextStyle], [Button], [ButtonStyle]
*/
export interface ButtonOptions {
    /** If set, auto-creates a [Text] with this label inside the button. */
    // @SuppressWarnings("optional-interface-property")
    text?: string
    /** Style applied to the auto-generated [Text]. Theme hover/press colors
        are still applied, but explicit values here take precedence. */
    // @SuppressWarnings("optional-interface-property")
    textStyle?: TextStyle
    /** When true, the button is dimmed and ignores all pointer events. */
    // @SuppressWarnings("optional-interface-property")
    disabled?: boolean
}

/*
Style configuration for a [Button] component.

Extends [Style] (layout/visual properties like [Style.width],
[Style.height], [Style.backgroundColor], [Style.padding],
[Style.stroke]) and [ButtonOptions] (text label, disabled state).

Adds button-specific properties: view type, shape, corners, size,
and hold-to-repeat action.

See also: [Style], [ButtonOptions], [Button]
*/
export interface ButtonStyle extends Style, ButtonOptions {
    /** Visual variant: [ButtonViewType.Filled], [ButtonViewType.Outlined],
        or [ButtonViewType.Empty]. Defaults to [ButtonViewType.Filled]. */
    // @SuppressWarnings("optional-interface-property")
    buttonView?: ButtonViewType
    /** Aspect ratio: [ButtonShapeType.Rectangle] or [ButtonShapeType.Equal].
        Defaults to [ButtonShapeType.Rectangle]. */
    // @SuppressWarnings("optional-interface-property")
    buttonShape?: ButtonShapeType
    /** Corner rounding: [ButtonCornersType.Full] (pill) or
        [ButtonCornersType.Rounded]. Defaults to [ButtonCornersType.Full]. */
    // @SuppressWarnings("optional-interface-property")
    buttonCorners?: ButtonCornersType
    /** Preset size: [ButtonSizeType.Small] or [ButtonSizeType.Large].
        Defaults to [ButtonSizeType.Small]. */
    // @SuppressWarnings("optional-interface-property")
    buttonSize?: ButtonSizeType
    /** Action that repeats while the button is held down. First call after
        500ms delay, then every 50ms. Counter increments each call. */
    // @SuppressWarnings("optional-interface-property")
    repeatableAction?: (count: long) => void
}

/*
An interactive button with hover, press, and click support.

[Button] handles pointer events, animates between idle/hovered/pressed
states, and resolves its appearance from the current [Theme].

## Click handling

ALWAYS use `onClick` in the style object. The content lambda runs during
the render pass — modifying state values there will crash with
"prohibited to modify a state when updating a call tree".

```ets
// CORRECT
Button({ text: "Click", onClick: () => { count.value++ } })

// WRONG — crashes
Button({ text: "Click" }) { count.value++ }
```

## Visual variants

```ets
// Filled pill button
Button({
  text: "Primary",
  buttonView: ButtonViewType.Filled,
  buttonCorners: ButtonCornersType.Full,
  buttonSize: ButtonSizeType.Large
})

// Outlined small button
Button({
  text: "Secondary",
  buttonView: ButtonViewType.Outlined,
  buttonSize: ButtonSizeType.Small
})
```

## Custom colors and corners

```ets
Button({
  text: "Custom",
  backgroundColor: Color.Orange,
  stroke: stroke(2, Color.Black),
  corners: RoundedCorners.dp(4),  // custom corner radius
  textStyle: { color: Color.White } as TextStyle
})
```

Explicit colors do NOT animate on hover/press — only theme-resolved
colors interpolate.

## Disabled state

```ets
Button({
  text: "Save", disabled: !isValid.value, onClick: () => { submit() }
})
```

## Hold-to-repeat

```ets
Button({
  text: "+",
  repeatableAction: (n: long) => { zoom.value += 0.1 }
})
```

## With content lambda (rich content)

```ets
Button({ onClick: () => { navigate("settings") } }, () => {
  Row({ contentGap: 8 }) {
    Image("icon.png", 24, 24)
    Text("Settings")
  }
})
```

## Related components

[Column] / [Row] — arranging multiple buttons.
[Container] — generic box; [Button] uses its theme styles internally.
[Text] — auto-generated label when `text` is set.
[ToggleButton] — two-state toggle built on [Button].
[Checkbox] — input control using [Button]'s base infrastructure.
[TextStyle] — styling the button's label.
[Theme] — default colors and sizing for all variants.
*/
@memo
export function Button(
    style: ButtonStyle,
    @memo
    content?: () => void
): void {
    Component(ThemeStyle('Button')) {
        UseBoxLayout()
        UseComponentInfo({ name: "Button" })

        const hoverableStyle = asHoverableStyle(style.disabled)
        UseStyle(hoverableStyle)

        const hovered = rememberHoveredState()
        const pressed = rememberPressedAnimation()

        // button size type
        const shape = style.buttonShape ?? ButtonShapeType.Rectangle
        if (shape === ButtonShapeType.Equal) {
            UseStyle(ThemeStyle('Button', 'Equal'))
        }
        if (shape === ButtonShapeType.Rectangle) {
            UseStyle(ThemeStyle('Button', 'Rectangle'))
        }

        // button view type
        const view = style.buttonView ?? ButtonViewType.Filled
        if (view == ButtonViewType.Filled) {
            UseStyle(ThemeStyle('Button', 'Filled'))
            if (hoverableStyle.hoverable !== true) {
                UseStyle(ThemeStyle('Button', 'FilledDisabled'))
            } else {
                const pressedFilter = ThemeStyle('Button', 'FilledPressed').filters
                UseStyle({
                    color: memoColor(
                        pressed.value,
                        ThemeStyle('Button', 'FilledPressed').color ?? AmbientTheme().colors.state.press,
                        hovered.value
                            ? ThemeStyle('Button', 'FilledHovered').color ?? AmbientTheme().colors.state.hover
                            : ThemeStyle('Button', 'Filled').color ?? AmbientTheme().colors.base.primary),
                    filters: pressed.value > 0.01 ? pressedFilter : undefined,
                })
            }
        }
        if (view === ButtonViewType.Outlined) {
            UseStyle(ThemeStyle('Button', 'Outlined'))
            if (hoverableStyle.hoverable !== true) {
                UseStyle(ThemeStyle('Button', 'OutlinedDisabled'))
            } else {
                const pressedFilter = ThemeStyle('Button', 'OutlinedPressed').filters
                UseStyle({
                    stroke: stroke(
                        ThemeStyle('Button', 'OutlinedPressed').stroke?.build().top ?? 2,
                        memoColor(pressed.value,
                            ThemeStyle('Button', 'OutlinedPressed').stroke?.build().color ?? AmbientTheme().colors.state.press,
                            hovered.value
                                ? ThemeStyle('Button', 'OutlinedHovered').stroke?.build().color ?? AmbientTheme().colors.state.hover
                                : ThemeStyle('Button', 'Outlined').stroke?.build().color ?? AmbientTheme().colors.base.primary)),
                    filters: pressed.value > 0.01 ? pressedFilter : undefined,
                })
            }
        }
        if (view === ButtonViewType.Empty) {
            UseStyle(ThemeStyle('Button', 'Empty'))
            if (hoverableStyle.hoverable !== true) {
                UseStyle(ThemeStyle('Button', 'EmptyDisabled'))
            } else {
                const pressedFilter = ThemeStyle('Button', 'EmptyPressed').filters
                UseStyle({
                    color: memoColor(
                        pressed.value,
                        ThemeStyle('Button', 'EmptyPressed').color ?? AmbientTheme().colors.state.press,
                        hovered.value
                            ? ThemeStyle('Button', 'EmptyHovered').color ?? AmbientTheme().colors.state.hover
                            : ThemeStyle('Button', 'Empty').color ?? AmbientTheme().colors.base.primary),
                    filters: pressed.value > 0.01 ? pressedFilter : undefined,
                })
            }
        }

        // corners
        const corners = style.buttonCorners ?? ButtonCornersType.Full
        if (corners === ButtonCornersType.Full) {
            UseStyle({
                corners: roundedCornersPct(50)
            })
        }
        if (corners === ButtonCornersType.Rounded) {
            UseStyle(ThemeStyle('Button', 'Rounded'))
        }

        // size
        const sizeType = style.buttonSize ?? ButtonSizeType.Small
        if (sizeType == ButtonSizeType.Small) {
            UseStyle(ThemeStyle('Button', 'Small'))
        }
        if (sizeType == ButtonSizeType.Large) {
            UseStyle(ThemeStyle('Button', 'Large'))
        }
        if (style.buttonShape !== ButtonShapeType.Equal) {
            UseStyle({ widthPolicy: SizePolicy.Wrapped })
        }

        // button text
        const text = style.text
        if (text !== undefined && text.length > 0) {
            Text(text, ThemeStyle('Button', 'Text') as TextStyle) {
                if (style.disabled ?? isContextDisabled()) {
                    if (view !== ButtonViewType.Filled) {
                        UseStyle(ThemeStyle('Button', 'TextDisabledEmpty'))
                    } else {
                        UseStyle(ThemeStyle('Button', 'TextDisabledFilled'))
                    }
                } else {
                    if (view !== ButtonViewType.Filled) {
                        UseStyle({
                            color: memoColor(
                                pressed.value,
                                ThemeStyle('Button', 'TextPressed').color ?? AmbientTheme().colors.state.press,
                                hovered.value
                                    ? ThemeStyle('Button', 'TextHovered').color ?? AmbientTheme().colors.state.hover
                                    : ThemeStyle('Button', 'Text').color ?? AmbientTheme().colors.base.primary)
                        })
                    }
                }
                const textStyle = style.textStyle
                // @SuppressWarnings("implicit-truthiness")
                if (textStyle) {
                    UseStyle(textStyle)
                    UseTextOptions(textStyle)
                }
            }
        }
        const action = style.repeatableAction
        if (action) { RepeatableAction(action) }

        // Auto-trigger haptic feedback on click when hapticFeedback is set on style.
        // Capture the haptic center outside the OnClick closure so
        // ambientHapticCenter() runs in a valid @memo scope (onClick
        // callbacks execute outside the rendering context).
        const hapticScene = style.hapticFeedback
        if (hapticScene !== undefined) {
            const scene: HapticScene = hapticScene
            const center = ambientHapticCenter()
            OnClick(() => {
                center?.trigger(scene)
            })
        }

        // TODO: made proper way to ignore [stroke] in passed style.
        UseStyle(style)
        content?.()
    }
}

/*
Creates a [Style] that controls hover feedback.

Used internally by [Button] to disable hover when the button is disabled.
Useful for custom components that need the same behavior:

```ets
UseStyle(asHoverableStyle(readOnly))
```
*/
@memo
export function asHoverableStyle(disabled?: boolean): Style {
    return { hoverable: !(disabled ?? isContextDisabled()) }
}


/*
Wires a hold-to-repeat action to the nearest ancestor component.

Call INSIDE a content lambda on any component supporting [OnPointerDown]
and [OnPointerUp]. The action fires:
1. Immediately on a quick tap (via [OnClick]).
2. After `delay` ms of holding, then every `period` ms until released.

Used by [Button.repeatableAction] internally.

```ets
Container({ width: 40, height: 40 }) {
  RepeatableAction((n: long) => { scrollBy(1) })
  Text("▼")
}
```
*/
@memo
export function RepeatableAction(action: (count: long) => void, period: int = 50, delay: int = 500): void {
    const animator = rememberAnimator<boolean, void>(false, (parameter: boolean) => parameter
        ? periodicAnimationWithDelay(delay, period, action)
        : constAnimation<void>(undefined))
    OnPointerDown(() => { animator.parameter = true })
    OnPointerUp(() => { animator.parameter = false })
    // device can send OnClick without OnDown & OnUp
    OnClick(() => { if (!animator.parameter) action(0) })
    animator.value
}

@memo
function rememberHoveredState(): ReadableState<boolean> {
    const state = rememberMutableState(false)
    OnPointerEnter(() => { state.value = true })
    OnPointerLeave(() => { state.value = false })
    return state
}

@memo
function rememberPressedAnimation(): ReadableState<float> {
    const animation = rememberAnimatedState<float>(() => linearTransition<float>(80, (value: number) => value.toFloat()), false)
    OnPointerDown(() => { animation.paused = false })
    OnPointerUp(() => { animation.paused = true })
    return animation
}

@memo
function memoColor(weight: float, target: Color, source: Color): Color {
    return lerpRGB(weight, source, target)
}
