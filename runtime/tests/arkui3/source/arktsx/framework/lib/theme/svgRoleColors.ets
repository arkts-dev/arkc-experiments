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

import { Color } from '../graphics'
import { Colors } from './colors'

/**
 * Symbolic SVG colour roles: the M3 `var(--role)` names an illustration may
 * reference, narrowed to the subset the theme's [Colors] can express — the same
 * selection ThemePalette.toColors makes when it projects the 49 roles onto the
 * 36 colour slots. The base accent families (`secondary`, `tertiary`) resolve to
 * [Colors.accent], which `toColors` fills with the mid-tone base roles; their
 * `*-container` siblings resolve to [Colors.container], the pale filled tones.
 * Mixing the two (a base fill on a container ink, or vice versa) reads, because
 * the base is the *same hue at a different tone* than its container — see
 * [Palette.Container].
 */

/** Resolves a kebab-case role name to a colour from the theme's [Colors]. */
export function resolveSvgRoleColor(name: string, colors: Colors): Color | undefined {
    switch (name) {
        // --- The semantic vocabulary -------------------------------------------------
        // An illustration states its *structure* — plate, accent, companion, ink —
        // and the theme says what those are. Each name resolves to a slot the theme
        // keeps contrast-correct against the others, so a drawing cannot pair a
        // shape with a background of the same tone: there is no `--accent-container`
        // to reach for. Because the lookup runs against the ambient theme, and a
        // card scopes that theme to its own kind, the same drawing renders on a
        // filled card and on an accent card without a character changing.
        case 'plate': return colors.background.secondary
        case 'accent': return colors.base.primary
        case 'on-accent': return colors.foreground.button
        case 'companion': return colors.accent.outline
        case 'line': return colors.accent.outlineVariant
        case 'ink': return colors.text.caption
        // --- The Material role names -------------------------------------------------
        // Kept for SVG already written against them. Prefer the vocabulary above:
        // nothing here stops a base fill landing on a container of the same family.
        case 'primary': return colors.base.primary
        case 'on-primary': return colors.foreground.button
        case 'primary-container': return colors.container.primary
        case 'on-primary-container': return colors.container.onPrimary
        case 'secondary': return colors.accent.secondary
        case 'on-secondary': return colors.accent.onSecondary
        case 'secondary-container': return colors.container.secondary
        case 'on-secondary-container': return colors.container.onSecondary
        case 'tertiary': return colors.accent.tertiary
        case 'on-tertiary': return colors.accent.onTertiary
        case 'tertiary-container': return colors.container.tertiary
        case 'on-tertiary-container': return colors.container.onTertiary
        case 'error': return colors.base.error
        case 'on-error': return colors.container.onError
        case 'error-container': return colors.container.error
        case 'on-error-container': return colors.container.onError
        case 'background': return colors.background.primary
        case 'on-background': return colors.foreground.level1
        case 'surface': return colors.background.surface
        case 'on-surface': return colors.foreground.level1
        case 'surface-variant': return colors.background.secondary
        case 'on-surface-variant': return colors.text.caption
        case 'outline': return colors.accent.outline
        case 'outline-variant': return colors.accent.outlineVariant
        case 'inverse-surface': return colors.inverse.surface
        case 'inverse-on-surface': return colors.inverse.onSurface
        case 'inverse-primary': return colors.inverse.primary
        default: return undefined
    }
}

/**
 * Rewrites `var(--role)` references in an SVG string to concrete hex colours
 * resolved from the theme's [Colors], so the SVG parser (which knows only
 * hex/rgb/hsl) can render them. Unrecognised roles are left untouched so the
 * parser's unknown-colour fallback applies rather than the token being dropped.
 * Returns the input string unchanged when there is no theme or no `var(--` to
 * avoid churning the caller's same-reference checks.
 */
export function substituteSvgRoleColors(svg: string, colors: Colors | undefined): string {
    if (colors === undefined) return svg
    const prefix = 'var(--'
    const suffix = ')'
    if (svg.indexOf(prefix) < 0) return svg
    let result = ''
    let cursor = 0
    while (true) {
        const start = svg.indexOf(prefix, cursor)
        if (start < 0) {
            result += svg.substring(cursor)
            break
        }
        const nameStart = start + prefix.length
        const end = svg.indexOf(suffix, nameStart)
        if (end < 0) {
            result += svg.substring(cursor)
            break
        }
        const name = svg.substring(nameStart, end).trim()
        const color = resolveSvgRoleColor(name, colors)
        result += svg.substring(cursor, start)
        result += color !== undefined ? '#' + color.toString() : svg.substring(start, end + suffix.length)
        cursor = end + suffix.length
    }
    return result
}
