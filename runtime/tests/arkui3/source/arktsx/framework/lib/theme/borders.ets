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

import {
    Indents,
    indents
} from "../layout/indents"
import {
    Color,
    Shadow,
    shadow,
    shadowBlur
} from "../graphics"


// TODO!
// ThemeBorderColors
// ThemeBorders
// ThemeTransitions

export enum Spacing {
    xs = 'xs',
    sm = 'sm',
    md = 'md',
    lg = 'lg',
    xl = 'xl',
    xxl = 'xxl'
}

/*
Named spacing values (dp) for use in [ThemeDescription].

Preset sizes: xs (2), sm (4), md (8), lg (12), xl (16), xxl (24).
Accessed by string key via [get].

See also: [ThemeDescription], [ThemePadding]
*/
export class ThemeSpacing {
    private spacingArray: Map<string, int>

    get(spacing: string): int | undefined {
        return this.spacingArray.get(spacing)
    }

    add(spacing: string, value: int): void {
        this.spacingArray.set(spacing, value)
    }

    private defaultSpacing: int = 8

    constructor() {
        this.spacingArray = new Map<string, int>()
        this.spacingArray.set(Spacing.xs, 2)
        this.spacingArray.set(Spacing.sm, 4)
        this.spacingArray.set(Spacing.md, 8)
        this.spacingArray.set(Spacing.lg, 10)
        this.spacingArray.set(Spacing.xl, 12)
        this.spacingArray.set(Spacing.xxl, 18)
    }

    get xs(): int {
        return this.get(Spacing.xs) ?? this.defaultSpacing
    }
    get sm(): int {
        return this.get(Spacing.sm) ?? this.defaultSpacing
    }
    get md(): int {
        return this.get(Spacing.md) ?? this.defaultSpacing
    }
    get lg(): int {
        return this.get(Spacing.lg) ?? this.defaultSpacing
    }
    get xl(): int {
        return this.get(Spacing.xl) ?? this.defaultSpacing
    }
    get xxl(): int {
        return this.get(Spacing.xxl) ?? this.defaultSpacing
    }

    set xs(value: int) {
        this.add(Spacing.xs, value)
    }
    set sm(value: int) {
        this.add(Spacing.sm, value)
    }
    set md(value: int) {
        this.add(Spacing.md, value)
    }
    set lg(value: int) {
        this.add(Spacing.lg, value)
    }
    set xl(value: int) {
        this.add(Spacing.xl, value)
    }
    set xxl(value: int) {
        this.add(Spacing.xxl, value)
    }
}

export enum Padding {
    none = 'none',
    xs = 'xs',
    sm = 'sm',
    md = 'md',
    lg = 'lg',
    xl = 'xl',
    xxl = 'xxl',
    containerPadding = 'containerPadding',
    textMargin = 'textMargin',
    textMarginLarge = 'textMarginLarge',
    textFieldPadding = 'textFieldPadding',
    buttonPadding = 'buttonPadding',
}

/*
Named padding presets ([Indents]) for use in [ThemeDescription].

Includes component-specific keys like `buttonPadding`, `textMargin`,
`textFieldPadding`, `containerPadding` in addition to size-based keys.
Accessed by string key via [get].

See also: [ThemeDescription], [ThemeSpacing], [Indents]
*/
export class ThemePadding {
    private paddingArray: Map<string, Indents>

    get(spacing: string): Indents | undefined {
        return this.paddingArray.get(spacing)
    }

    add(spacing: string, value: Indents): void {
        this.paddingArray.set(spacing, value)
    }

    private defaultPadding: Indents = indents(4)
    constructor() {
        this.paddingArray = new Map<string, Indents>()
        this.paddingArray.set(Padding.none, indents(0))
        this.paddingArray.set(Padding.xs, indents(2))
        this.paddingArray.set(Padding.sm, indents(4))
        this.paddingArray.set(Padding.md, indents(6))
        this.paddingArray.set(Padding.lg, indents(10))
        this.paddingArray.set(Padding.xl, indents(16))
        this.paddingArray.set(Padding.xxl, indents(20))
        this.paddingArray.set(Padding.containerPadding, indents(8))
        this.paddingArray.set(Padding.textMargin, indents(4, 0, 4, 4))
        this.paddingArray.set(Padding.textMarginLarge, indents(4, 0, 4, 8))
        this.paddingArray.set(Padding.textFieldPadding, indents(14, 5))
        this.paddingArray.set(Padding.buttonPadding, indents(8, 4, 8, 4))
    }

    get none(): Indents {
        return this.get(Padding.none) ?? indents(0)
    }
    get xs(): Indents {
        return this.get(Padding.xs) ?? this.defaultPadding
    }
    get sm(): Indents {
        return this.get(Padding.sm) ?? this.defaultPadding
    }
    get md(): Indents {
        return this.get(Padding.md) ?? this.defaultPadding
    }
    get lg(): Indents {
        return this.get(Padding.lg) ?? this.defaultPadding
    }
    get xl(): Indents {
        return this.get(Padding.xl) ?? this.defaultPadding
    }
    get xxl(): Indents {
        return this.get(Padding.xxl) ?? this.defaultPadding
    }
    get textMargin(): Indents {
        return this.get(Padding.textMargin) ?? this.defaultPadding
    }
    get textMarginLarge(): Indents {
        return this.get(Padding.textMarginLarge) ?? this.defaultPadding
    }
    get textFieldPadding(): Indents {
        return this.get(Padding.textFieldPadding) ?? this.defaultPadding
    }
    get buttonPadding(): Indents {
        return this.get(Padding.buttonPadding) ?? this.defaultPadding
    }
    get containerPadding(): Indents {
        return this.get(Padding.containerPadding) ?? this.defaultPadding
    }

    set sm(value: Indents) {
        this.add(Padding.sm, value)
    }
    set md(value: Indents) {
        this.add(Padding.md, value)
    }
    set lg(value: Indents) {
        this.add(Padding.lg, value)
    }
    set textMargin(value: Indents) {
        this.add(Padding.textMargin, value)
    }
    set textMarginLarge(value: Indents) {
        this.add(Padding.textMarginLarge, value)
    }
    set textFieldPadding(value: Indents) {
        this.add(Padding.textFieldPadding, value)
    }
    set buttonPadding(value: Indents) {
        this.add(Padding.buttonPadding, value)
    }
    set containerPadding(value: Indents) {
        this.add(Padding.containerPadding, value)
    }
}

export enum Shadows {
    xs = "xs",
    sm = "sm",
    md = "md",
    lg = "lg",
    xl = "xl",
    xxl = "xxl",
    none = "none",
    blurSm = "blurSm",
    blurMd = "blurMd"
}

/*
Named shadow presets ([Shadow]) for use in [ThemeDescription].

Sizes: xs, sm, md, lg, xl, xxl, none, blurSm, blurMd.
Accessed by string key via [get].

See also: [ThemeDescription], [Shadow]
*/
export class ThemeShadows {
    private shadowsArray: Map<string, Shadow>

    get(spacing: string): Shadow | undefined {
        return this.shadowsArray.get(spacing)
    }

    add(spacing: string, value: Shadow): void {
        this.shadowsArray.set(spacing, value)
    }

    private defaultShadow: Shadow = shadow(0)
    constructor() {
        this.shadowsArray = new Map<string, Shadow>()
        this.shadowsArray.set(Shadows.none, shadow(0))
        this.shadowsArray.set(Shadows.xs, shadow(1, Color.Black))
        this.shadowsArray.set(Shadows.sm, shadow(2, Color.Black))
        this.shadowsArray.set(Shadows.md, shadow(3, Color.Black))
        this.shadowsArray.set(Shadows.lg, shadow(5, Color.Black))
        this.shadowsArray.set(Shadows.xl, shadow(10, Color.Black))
        this.shadowsArray.set(Shadows.xxl, shadow(20, Color.Black))
        this.shadowsArray.set(Shadows.blurSm, shadowBlur(undefined, 4, Color.Black))
        this.shadowsArray.set(Shadows.blurMd, shadowBlur(undefined, 5, Color.Black))
    }

    get xs(): Shadow {
        return this.get(Shadows.xs) ?? this.defaultShadow
    }
    get sm(): Shadow {
        return this.get(Shadows.sm) ?? this.defaultShadow
    }
    get md(): Shadow {
        return this.get(Shadows.md) ?? this.defaultShadow
    }
    get lg(): Shadow {
        return this.get(Shadows.lg) ?? this.defaultShadow
    }
    get xl(): Shadow {
        return this.get(Shadows.xl) ?? this.defaultShadow
    }
    get xxl(): Shadow {
        return this.get(Shadows.xxl) ?? this.defaultShadow
    }
    get none(): Shadow {
        return this.get(Shadows.none) ?? this.defaultShadow
    }
    get blurSm(): Shadow {
        return this.get(Shadows.blurSm) ?? this.defaultShadow
    }
    get blurMd(): Shadow {
        return this.get(Shadows.blurMd) ?? this.defaultShadow
    }

    set xs(value: Shadow) {
        this.add(Shadows.xs, value)
    }
    set sm(value: Shadow) {
        this.add(Shadows.sm, value)
    }
    set md(value: Shadow) {
        this.add(Shadows.md, value)
    }
    set lg(value: Shadow) {
        this.add(Shadows.lg, value)
    }
    set xl(value: Shadow) {
        this.add(Shadows.xl, value)
    }
    set xxl(value: Shadow) {
        this.add(Shadows.xxl, value)
    }
    set none(value: Shadow) {
        this.add(Shadows.none, value)
    }
    set blurSm(value: Shadow) {
        this.add(Shadows.blurSm, value)
    }
    set blurMd(value: Shadow) {
        this.add(Shadows.blurMd, value)
    }
}

export enum Stroke {
    none = 'none',
    xs = 'xs',
    sm = 'sm',
    md = 'md',
    lg = 'lg',
    xl = 'xl',
    xxl = 'xxl'
}

/*
Named stroke-width presets (dp) for use in [ThemeDescription].

Sizes: xs, sm, md, lg, xl, xxl.
Accessed by string key via [get].

See also: [ThemeDescription], [ThemeSpacing]
*/
export class ThemeStroke {
    private strokeArray: Map<string, number>

    get(stroke: string): number | undefined {
        return this.strokeArray.get(stroke)
    }

    add(stroke: string, value: number): void {
        this.strokeArray.set(stroke, value)
    }

    private defaultStroke: number = 1

    constructor() {
        this.strokeArray = new Map<string, number>()
        this.strokeArray.set(Stroke.none, 0)
        this.strokeArray.set(Stroke.xs, 1)
        this.strokeArray.set(Stroke.sm, 2)
        this.strokeArray.set(Stroke.md, 4)
        this.strokeArray.set(Stroke.lg, 8)
        this.strokeArray.set(Stroke.xl, 12)
    }

    get none(): number {
        return 0
    }
    get xs(): number {
        return this.get(Stroke.xs) ?? this.defaultStroke
    }
    get sm(): number {
        return this.get(Stroke.sm) ?? this.defaultStroke
    }
    get xl(): number {
        return this.get(Stroke.xl) ?? this.defaultStroke
    }

    set xs(value: number) {
        this.add(Stroke.xs, value)
    }
    set sm(value: number) {
        this.add(Stroke.sm, value)
    }
    set xl(value: number) {
        this.add(Stroke.xl, value)
    }
}
