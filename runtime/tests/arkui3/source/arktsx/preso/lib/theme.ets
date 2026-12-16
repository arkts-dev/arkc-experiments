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

import { memo } from "arkui.incremental.runtime.annotations"
import { remember } from "arkui.incremental.runtime"
import {
    AmbientTheme,
    Color,
    Colors,
    ERROR_FALLBACK,
    extendedRolesFor,
    FontFamily,
    FontLoader,
    lerpRGB,
    OrientedFlowStyle,
    RoundedCornerShape,
    Shapes,
    Style,
    StyleMaker,
    textOptions,
    TextStyle,
    Theme,
    ThemeDescription,
    ThemePalette,
    ThemeSpacing,
    Typography,
    withTheme,
} from "arktsx.ui"
import { FontStyle } from "arktsx.graphics"

/**
 * Read-only view of the deck's tokens, projected from the ambient arkui3 [Theme].
 *
 * The nine legacy fields are kept because every widget reads them, but each is now
 * a *name for a role* rather than a colour of its own -- `accentAlt` is the theme's
 * secondary hue family, `surfaceBorder` its outline variant. Before, the nine were
 * a separate vocabulary translated through the framework's slots in both
 * directions, and the translation lost something at each end: `accentAlt` was read
 * back out of `special.info`, a *semantic* slot, so a deck's second accent changed
 * hue with whatever colour its "info" happened to be; `surfaceBorder` was read out
 * of `foreground.level4`, a text-emphasis slot, so a hairline and the
 * lowest-emphasis label were forced to be the same colour.
 *
 * The roles are exposed directly beside them, so a widget that needs a tonal
 * container, a standout surface, or a brand tone that survives light/dark can ask
 * for one instead of tinting `accent` with an alpha and hoping.
 */
export class SlideTheme {
    private readonly colors: Colors
    /** Corner radius for cards and media, in dp. */
    readonly radius: int
    /** Outer horizontal margin of slide content, in dp. */
    readonly gutter: int
    /** Default spacing between sibling blocks, in dp. */
    readonly gap: int
    /** Hero display size (covers, big numbers). */
    readonly displaySize: int
    /** Slide title size. */
    readonly titleSize: int
    /** Subtitle / section label size. */
    readonly subtitleSize: int
    /** Body copy size. */
    readonly bodySize: int
    /** Caption / kicker / footer size. */
    readonly captionSize: int
    /** Face for all slide text (from the theme's typography). */
    readonly fontFamily: FontFamily

    constructor(
        colors: Colors,
        radius: int,
        gutter: int,
        gap: int,
        displaySize: int,
        titleSize: int,
        subtitleSize: int,
        bodySize: int,
        captionSize: int,
        fontFamily: FontFamily,
    ) {
        this.colors = colors
        this.radius = radius
        this.gutter = gutter
        this.gap = gap
        this.displaySize = displaySize
        this.titleSize = titleSize
        this.subtitleSize = subtitleSize
        this.bodySize = bodySize
        this.captionSize = captionSize
        this.fontFamily = fontFamily
    }

    // ---- the nine legacy names, each now standing for a role ----

    /** Page ground. */
    get background(): Color { return this.colors.background.primary }
    /** Card / panel fill. */
    get surface(): Color { return this.colors.background.surface }
    /** A band inside a card: zebra striping, an inset panel, a track. */
    get surfaceAlt(): Color { return this.colors.background.secondary }
    /** Hairline edge of surfaces. */
    get surfaceBorder(): Color { return this.colors.accent.outlineVariant }
    /**
     * The three text weights are the framework's emphasis *ramp*
     * (`foreground.level1..3`), not three of its `text.*` slots.
     *
     * The difference is not cosmetic. `toColors()` maps the `text` slots by
     * *purpose* — every heading level takes `onSurface`, `body` and `caption`
     * take `onSurfaceVariant` — because in the reference hierarchy comes from
     * type size and colour carries emphasis. Reading `text.body` for
     * `textPrimary` therefore made the *primary* text the weaker tone, and
     * reading `text.h4`/`text.h5` for the other two made both of them the
     * stronger one: secondary and muted collapsed to the same colour, above
     * primary. Measured on a live board, a step label and its detail line were
     * the identical `#C3C0FF`.
     *
     * `level1..3` is the ramp the palette actually populates — `onSurface` at
     * descending alpha — and it is what the nine-role presets write too
     * (`level1: textPrimary, level2: textSecondary, level3: textMuted`), so the
     * two paths agree instead of merely both working.
     */
    get textPrimary(): Color { return this.colors.foreground.level1 }
    get textSecondary(): Color { return this.colors.foreground.level2 }
    get textMuted(): Color { return this.colors.foreground.level3 }
    /** Primary brand hue (bars, bullets, emphasis). */
    get accent(): Color { return this.colors.base.primary }
    /** Second brand hue. */
    get accentAlt(): Color { return this.colors.accent.secondary }
    /** Content on top of `accent`. */
    get onAccent(): Color { return this.colors.foreground.button }

    // ---- roles, for widgets with something specific to say ----

    get primary(): Color { return this.colors.base.primary }
    get onPrimary(): Color { return this.colors.foreground.button }
    get primaryContainer(): Color { return this.colors.container.primary }
    get onPrimaryContainer(): Color { return this.colors.container.onPrimary }
    get secondary(): Color { return this.colors.accent.secondary }
    get onSecondary(): Color { return this.colors.accent.onSecondary }
    get secondaryContainer(): Color { return this.colors.container.secondary }
    get onSecondaryContainer(): Color { return this.colors.container.onSecondary }
    get tertiary(): Color { return this.colors.accent.tertiary }
    get onTertiary(): Color { return this.colors.accent.onTertiary }
    get tertiaryContainer(): Color { return this.colors.container.tertiary }
    get onTertiaryContainer(): Color { return this.colors.container.onTertiary }
    get error(): Color { return this.colors.base.error }
    get errorContainer(): Color { return this.colors.container.error }
    get onErrorContainer(): Color { return this.colors.container.onError }
    get outline(): Color { return this.colors.accent.outline }

    /**
     * A surface that runs opposite to the theme -- light in a dark deck, dark in a
     * light one. This is how a slide stands out without spending a hue, and it is
     * the only way to get a genuinely light slide inside a dark deck.
     */
    get inverseSurface(): Color { return this.colors.inverse.surface }
    get inverseOnSurface(): Color { return this.colors.inverse.onSurface }
    get inversePrimary(): Color { return this.colors.inverse.primary }

    /**
     * One fixed tone step darker than the matching accent, same hue and chroma.
     * Use where two related surfaces must be told apart and the separation has to
     * hold: adjacent steps of the surface ladder are 2-4 tones apart, which lands
     * at the threshold of perceptibility for some hues and below it for others.
     */
    get primaryDim(): Color { return this.colors.dim.primary }
    get secondaryDim(): Color { return this.colors.dim.secondary }
    get tertiaryDim(): Color { return this.colors.dim.tertiary }

    /**
     * Brand tones that do NOT change with light/dark. A logo, a banner, or a mark
     * that has to stay recognisable in either mode wants these rather than the
     * roles above, every one of which flips.
     */
    get primaryFixed(): Color { return this.colors.fixed.primary }
    get onPrimaryFixed(): Color { return this.colors.fixed.onPrimary }
    get primaryFixedDim(): Color { return this.colors.fixed.primaryDim }

    /** The veil that goes between a photograph and the text set over it. */
    get scrim(): Color { return this.colors.scrim.color }

    /**
     * Direction-of-change for a delta. The reference has no role meaning "good":
     * its palette carries `error` and no counterpart, so these read the
     * hand-written semantic slots and do not move with the seed. They are still
     * roles rather than literals, which is what lets a theme take a stand on
     * them — the three used to be a green, a red and a hardcoded grey inside the
     * stat components.
     */
    get positive(): Color { return this.colors.special.success }
    get negative(): Color { return this.colors.base.error }
    /** The "in flight, look here" tone — a timeline's current milestone. */
    get attention(): Color { return this.colors.special.warning }

    // ---- the accent families, addressable by position ----

    /**
     * The accent hue family at `index`, cycling through all three. A component
     * with N distinct siblings — steps of a process, series of a chart — colours
     * them from here rather than from `accent`, so the second and third families
     * carry their share of the deck instead of one hue doing all the work.
     */
    accentAt(index: int): Color {
        const which = index % 3
        if (which < 0) return this.primary
        if (which == 1) return this.secondary
        if (which == 2) return this.tertiary
        return this.primary
    }

    /** The ink for a surface filled by [accentAt] — the same family's `on` role. */
    onAccentAt(index: int): Color {
        const which = index % 3
        if (which < 0) return this.onPrimary
        if (which == 1) return this.onSecondary
        if (which == 2) return this.onTertiary
        return this.onPrimary
    }

    /**
     * Distinct series colours for charts: the three accent hue families at their
     * own tones, two tones of the primary, and a neutral -- a set related by
     * construction.
     *
     * It used to be `[primary, success, error, info, warning, level2]`: three
     * accents and three semantic colours with no relationship between them, which
     * is why an emerald deck drew an emerald series beside an unrelated green.
     */
    get seriesColors(): Array<Color> {
        const out: Array<Color> = []
        out.push(this.colors.base.primary)
        out.push(this.colors.accent.secondary)
        out.push(this.colors.accent.tertiary)
        out.push(this.colors.fixed.primaryDim)
        out.push(this.colors.dim.primary)
        out.push(this.colors.accent.outline)
        return out
    }

    /** Projects an arkui3 [Theme]'s tokens onto preso's accessors (gutter/gap from [ThemeSpacing], scale from [Typography]). */
    static fromTheme(theme: Theme): SlideTheme {
        const typography = theme.typography
        return new SlideTheme(
            theme.colors,
            theme.shapes.large.value(),
            theme.spacing.get("gutter") ?? 88,
            theme.spacing.get("gap") ?? 24,
            typography.h1.fontSize.toInt(),
            typography.h2.fontSize.toInt(),
            typography.h4.fontSize.toInt(),
            typography.body1.fontSize.toInt(),
            typography.caption.fontSize.toInt(),
            typography.h1.fontFamily,
        )
    }
}

/**
 * Builds a [Colors] from the nine preso roles.
 *
 * The extended families — `container`, `inverse`, `fixed`, `dim`, `accent`,
 * `scrim` — are *derived here* rather than left to `Colors`' field defaults.
 * They used to be omitted, which meant every one of the six named palettes fell
 * back to the light baseline: [`Callout`] in a dark deck painted a pale
 * lavender box, because it asks for `container.tertiary` and got the reference's
 * light value. A dark palette and a light one now differ in all of them.
 *
 * TODO(reference): these are RGB mixes, not tones. The reference would take each
 * one from its palette's tone ladder, which is unavailable here — these palettes
 * are hand-written brand colours, not derived, so there is no ladder to take a
 * tone from. A deck that wants exact tonal containers should be themed from a
 * triplet via [paletteSlideTheme] instead.
 */
function slideColors(
    background: Color,
    surface: Color,
    border: Color,
    textPrimary: Color,
    textSecondary: Color,
    textMuted: Color,
    accent: Color,
    accentAlt: Color,
    onAccent: Color,
): Colors {
    // Read off the ground rather than passed in: the six presets are
    // single-brightness constants, so each knows whether it is dark by what its
    // page looks like.
    const isDark: boolean = background.luma < 0.5
    const roles = extendedRolesFor(background, surface, accent, accentAlt, onAccent, textPrimary, border, isDark)
    return Colors.fromPalette(
        { primary: accent, error: ERROR_FALLBACK, disable: textMuted },
        { primary: background, secondary: surface, surface: surface },
        // level4 is the weakest *text* emphasis, not the hairline. The hairline has
        // a role of its own below; sharing one colour between a divider and a label
        // is what made the lowest-emphasis text unreadable in the flat Huawei
        // palette, where the divider is #C0BFBF on white.
        { button: onAccent, level1: textPrimary, level2: textSecondary, level3: textMuted,
          level4: textMuted.withAlpha(0x66), select: accent },
        { hover: accent.withAlpha(230), press: accent.withAlpha(204) },
        { rating: Color.rgb(0xF7, 0xCE, 0x00), warning: Color.rgb(0xF7, 0xCE, 0x00), info: accentAlt, success: Color.rgb(0x64, 0xBB, 0x5C) },
        { h1: textPrimary, h2: textPrimary, h3: textPrimary, h4: textSecondary, h5: textMuted, caption: textMuted, body: textPrimary },
        // The families the nine-role input cannot name are derived by the
        // framework, so this palette and an a2ui wire theme of the same colours
        // agree on what a container, an inverse page or a fixed tone is.
        roles.container, roles.inverse, roles.fixed, roles.dim, roles.accent, roles.scrim)
}

// Preso's five type roles map onto Typography slots — display→h1, title→h2,
// subtitle→h4, body→body1, caption→caption.
function makeTypography(family: FontFamily, display: int, title: int, subtitle: int, body: int, caption: int): Typography {
    return new Typography(
        family,
        textOptions(display, FontStyle.NORMAL, family),   // h1 (display)
        textOptions(title, FontStyle.NORMAL, family),     // h2 (title)
        undefined,              // h3
        textOptions(subtitle, FontStyle.NORMAL, family),  // h4 (subtitle)
        undefined,              // h5
        undefined,              // h6
        undefined,              // subtitle1
        undefined,              // subtitle2
        textOptions(body, FontStyle.NORMAL, family),      // body1
        undefined,              // body2
        undefined,              // button
        textOptions(caption, FontStyle.NORMAL, family),   // caption
        undefined,              // overline
    )
}

// A density profile is the type scale + spacing a deck lays out in. Slide
// content is bound to density: the spacious hero style and the dense
// text-heavy style are different content authored with different scaffolds,
// not a runtime toggle over the same slides. `SPACIOUS` is the American
// one-idea-per-slide scale; `DENSE` packs many text blocks onto a slide.
interface SlideDensity {
    typography: Typography
    gutter: int
    gap: int
}

const SPACIOUS: SlideDensity = { typography: makeTypography(FontFamily.Default, 92, 54, 28, 26, 15), gutter: 88, gap: 24 }
// `DENSE` keeps body/caption tight but gives display/title real presence: at 32
// a dense slide's title sat only 12px above its body text and read as a label
// rather than a heading.
const DENSE: SlideDensity = { typography: makeTypography(FontFamily.Default, 56, 40, 26, 20, 16), gutter: 40, gap: 10 }

// The Huawei VI prescribes dedicated Huawei Sans / FounderType LanTing Hei for
// brand applications, and Arial / Microsoft YaHei as the general slide fonts
// (02-16/02-17). Those faces are proprietary and cannot ship with preso;
// HarmonyOS Sans SC — Huawei's own family, freely licensed for bundling (see
// resources/fonts/LICENSE-HarmonyOS-Sans.txt) and covering Latin + CJK in one
// family — is the redistributable stand-in. Both weights register under the
// family name "HarmonyOS Sans SC"; text style (NORMAL/BOLD) then resolves the
// weight through the font collection (FontLoader.resolve → setFontFamilies),
// matching the VI's regular-body/bold-title pairing.
const HARMONYOS_SANS_REGULAR: string = "resources/fonts/HarmonyOS_SansSC_Regular.ttf"
const HARMONYOS_SANS_BOLD: string = "resources/fonts/HarmonyOS_SansSC_Bold.ttf"

/**
 * Registers the bundled HarmonyOS Sans SC faces (Regular + Bold) so bold slide
 * text resolves a true bold weight. The regular face would also self-load on
 * first render, but nothing references the bold file's URL, so eager
 * registration is what makes the bold weight available — without it the
 * family silently falls back to the system sans for bold. Registration is
 * 17 MB of synchronous file I/O, so the entry points call this only when the
 * deck's theme actually uses the family (see [usesHuaweiFont]); a custom
 * theme built on [huaweiFontFamily] must call it itself.
 */
export function registerHuaweiFonts(): void {
    FontLoader.registerFontFile(HARMONYOS_SANS_REGULAR)
    FontLoader.registerFontFile(HARMONYOS_SANS_BOLD)
}

// One handle for every caller — a fresh `fromUrl` per call would mint a new
// family object each time and defeat style dedupe (see the monoFace idiom).
const huaweiSansFace: FontFamily = FontFamily.fromUrl(HARMONYOS_SANS_REGULAR)

/** The HarmonyOS Sans SC family handle — a lazy handle; the file loads on first use. */
export function huaweiFontFamily(): FontFamily {
    return huaweiSansFace
}

/** Whether `theme` sets its type in HarmonyOS Sans SC (via [huaweiFontFamily] / [withDensityFont]). */
export function usesHuaweiFont(theme: Theme): boolean {
    const family = theme.typography.h1.fontFamily
    // Identity catches themes built on the exported [huaweiFontFamily] handle;
    // the string compare catches an independently-built `fromUrl` of the same
    // file (identity alone would miss those — `fromUrl` mints fresh objects).
    // @SuppressWarnings("constant-condition")
    return family === huaweiSansFace || (family !== undefined && family.toString() === HARMONYOS_SANS_REGULAR)
}

/** The same type scale and spacing as `density`, re-set in `family`. */
function withDensityFont(density: SlideDensity, family: FontFamily): SlideDensity {
    const typography = density.typography
    return {
        typography: makeTypography(
            family,
            typography.h1.fontSize.toInt(),
            typography.h2.fontSize.toInt(),
            typography.h4.fontSize.toInt(),
            typography.body1.fontSize.toInt(),
            typography.caption.fontSize.toInt(),
        ),
        gutter: density.gutter,
        gap: density.gap,
    }
}

// Huawei decks render in HarmonyOS Sans SC at both densities.
const HUAWEI_SPACIOUS: SlideDensity = withDensityFont(SPACIOUS, huaweiFontFamily())
const HUAWEI_DENSE: SlideDensity = withDensityFont(DENSE, huaweiFontFamily())

function presoSpacing(gutter: int, gap: int): ThemeSpacing {
    const spacing = new ThemeSpacing()
    spacing.add("gutter", gutter)
    spacing.add("gap", gap)
    return spacing
}

// GraphWidget resolves ThemeStyle("Graph", "Description") / ThemeStyle("Graph",
// "Legend") / ThemeStyle("Text", "h4") for its legend, then `as`-casts them to
// OrientedFlowStyle / TextStyle. ArkTS object literals are nominal at runtime, so
// each sub-style must be declared with its real type or the cast throws
// ClassCastError. Preso themes are otherwise token-only; these are the only
// builders they carry, and only to satisfy the chart's legend.
function graphStyleMaker(description: ThemeDescription, isDark: boolean): Style {
    const descriptionStyle: OrientedFlowStyle = {
        color: Color.Transparent,
    }
    const legendStyle: Style = {
        width: 12,
        height: 12,
    }
    // The legend swatch and its label, both under the chart's own key.
    const legendLabelStyle: TextStyle = {
        fontSize: 14,
        color: description.colors.text.h4,
    }
    return {
        innerStyles: new Map<string, Style>([
            ["Description", descriptionStyle],
            ["Legend", legendStyle],
            ["LegendLabel", legendLabelStyle],
        ]),
    }
}

function textStyleMaker(description: ThemeDescription, isDark: boolean): Style {
    const h4Style: TextStyle = {
        fontSize: 14,
        color: description.colors.text.body,
    }
    return {
        innerStyles: new Map<string, Style>([
            ["h4", h4Style],
        ]),
    }
}

function makeSlideTheme(colors: Colors, density: SlideDensity, radius: int, isDark: boolean): Theme {
    const shapes = new Shapes()
    shapes.large = RoundedCornerShape(radius)
    const description = new ThemeDescription(colors, density.typography, shapes, presoSpacing(density.gutter, density.gap))
    const theme = new Theme(description, isDark)
    theme.setStyle("Graph", graphStyleMaker)
    theme.setStyle("Text", textStyleMaker)
    return theme
}

/** The dense profile as a [SlideDensitySpec], for consumers that re-project a theme at it. */
export const DENSE_DENSITY: SlideDensitySpec = {
    display: 56,
    title: 40,
    subtitle: 26,
    body: 20,
    caption: 16,
    gutter: 40,
    gap: 10,
}

/**
 * Re-projects a theme at another density — the same palette, radii and component
 * styles at a different type scale and spacing.
 *
 * This is what a "dense" variant should be. Preso's `DENSE_HUAWEI_THEME` is a
 * *palette* as well as a scale, so a dense block dropped into a dark deck came
 * out flat white: the density change took the colours with it. Density is a
 * property of the layout, and only the layout should move.
 */
export function themeWithDensity(theme: Theme, density: SlideDensitySpec): Theme {
    const family = theme.typography.h1.fontFamily
    return theme.copyWithTypeAndSpacing(
        makeTypography(family, density.display, density.title, density.subtitle, density.body, density.caption),
        presoSpacing(density.gutter, density.gap),
    )
}

/** The ambient slide theme, re-projected dense. The colours do not move. */
@memo
export function withDenseSlideTheme(@memo content: () => void): void {
    const ambient = AmbientTheme()
    withTheme(remember((): Theme => themeWithDensity(ambient, DENSE_DENSITY)), content)
}

/**
 * Builds a slide theme from a derived role set — the
 * `{primary, selection model, light/dark}` triplet resolved into its 49 roles.
 *
 * This is preso's proper entry point: the full role set comes in, so a widget can
 * ask for a container, an inverse surface or a fixed tone, where
 * a nine-colour spec can only describe the roles
 * someone thought of in advance.
 */
export function paletteSlideTheme(palette: ThemePalette, density: SlideDensitySpec, radius: int): Theme {
    const typography = makeTypography(
        FontFamily.Default, density.display, density.title, density.subtitle, density.body, density.caption)
    const slideDensity: SlideDensity = { typography: typography, gutter: density.gutter, gap: density.gap }
    return makeSlideTheme(palette.toColors(), slideDensity, radius, palette.isDark)
}

/** Rebuilds a theme with a different face, preserving its palette, radii, spacing and darkness. */
export function themeWithFont(theme: Theme, family: FontFamily): Theme {
    const typography = theme.typography
    const description = new ThemeDescription(
        theme.colors,
        makeTypography(
            family,
            typography.h1.fontSize.toInt(),
            typography.h2.fontSize.toInt(),
            typography.h4.fontSize.toInt(),
            typography.body1.fontSize.toInt(),
            typography.caption.fontSize.toInt(),
        ),
        theme.shapes,
        theme.spacing,
    )
    return new Theme(description, theme.isDark)
}

// Five palettes, named so the spacious and dense profiles can share them.
const MIDNIGHT_COLORS: Colors = slideColors(
    Color.rgb(11, 13, 20),      // background
    Color.rgb(22, 26, 38),      // surface
    Color.rgb(40, 46, 62),      // surfaceBorder
    Color.rgb(235, 240, 248),   // textPrimary
    Color.rgb(168, 178, 196),   // textSecondary
    Color.gray(120),            // textMuted
    Color.rgb(88, 156, 255),    // accent
    Color.rgb(150, 120, 255),   // accentAlt
    Color.White,                // onAccent
)

const LIGHT_COLORS: Colors = slideColors(
    Color.rgb(248, 249, 252),   // background
    Color.White,                // surface
    Color.rgb(226, 230, 238),   // surfaceBorder
    Color.rgb(22, 26, 34),      // textPrimary
    Color.rgb(70, 78, 92),      // textSecondary
    Color.gray(130),            // textMuted
    Color.rgb(37, 99, 235),     // accent
    Color.rgb(124, 58, 237),    // accentAlt
    Color.White,                // onAccent
)

const AURORA_COLORS: Colors = slideColors(
    Color.rgb(12, 16, 28),      // background
    Color.rgb(20, 28, 40),      // surface
    Color.rgb(36, 48, 66),      // surfaceBorder
    Color.rgb(230, 240, 240),   // textPrimary
    Color.rgb(150, 178, 184),   // textSecondary
    Color.gray(120),            // textMuted
    Color.rgb(52, 211, 153),    // accent
    Color.rgb(244, 114, 182),   // accentAlt
    Color.rgb(8, 14, 20),       // onAccent
)

// Huawei corporate — aligned to the official brand VI (Huawei eKit Brand Visual
// Identity Guidelines v2 + Enterprise BG Partner Co-Branding Guidelines, mirrored
// in ~/src/huawei-guidelines/corporate/). Brand red is exactly #C7000B (PANTONE
// 185C, CMYK 0/100/100/20) — the VI fixes it and forbids other reds. The slide
// template prescribes neutral text: titles bold black, body "80% grey" (#333333),
// giving the 333333/666666/999999 ladder. Deep blue #0066CC is a cool auxiliary
// (VI color priority tier 3) for secondary emphasis — code strings, inline code.
// Flat white pages, thin gray hairlines, sharp corners (radius 0) match the VI's
// square-edged slide templates.
const HUAWEI_COLORS: Colors = slideColors(
    Color.rgb(255, 255, 255),   // background  #FFFFFF (VI slide template)
    Color.rgb(255, 255, 255),   // surface     #FFFFFF (flat — no card fill)
    Color.rgb(204, 204, 204),   // surfaceBorder #CCCCCC (thin gray rule)
    Color.rgb(51, 51, 51),      // textPrimary #333333 (titles, bold)
    Color.rgb(102, 102, 102),   // textSecondary #666666 (body)
    Color.rgb(153, 153, 153),   // textMuted   #999999 (captions/notes)
    Color.rgb(199, 0, 11),      // accent      #C7000B (brand red, PANTONE 185C)
    Color.rgb(0, 102, 204),     // accentAlt   #0066CC (cool auxiliary — secondary
                                //  emphasis: code strings, inline code. A soft
                                //  red here made every emphasis red-on-red)
    Color.White,                // onAccent
)

const HUAWEI_DARK_COLORS: Colors = slideColors(
    Color.rgb(20, 23, 28),      // background  #14171C
    Color.rgb(30, 34, 41),      // surface     #1E2229
    Color.rgb(51, 57, 69),      // surfaceBorder #333945
    Color.rgb(240, 242, 245),   // textPrimary #F0F2F5
    Color.rgb(168, 176, 186),   // textSecondary #A8B0BA
    Color.rgb(111, 118, 128),   // textMuted   #6F7680
    Color.rgb(199, 0, 11),      // accent      #C7000B (brand red, PANTONE 185C)
    Color.rgb(76, 156, 255),    // accentAlt   #4C9EFF (blue lift for dark ground)
    Color.White,                // onAccent
)

/** Type-scale and spacing numbers a slide theme is built at (see [SlideDensity]). */
export interface SlideDensitySpec {
    display: int
    title: int
    subtitle: int
    body: int
    caption: int
    gutter: int
    gap: int
}

/** Default dark theme — deep navy ground, blue/violet accents. */
export const MIDNIGHT_THEME: Theme = makeSlideTheme(MIDNIGHT_COLORS, SPACIOUS, 16, true)

/** Light theme — paper ground, blue/violet accents. */
export const LIGHT_THEME: Theme = makeSlideTheme(LIGHT_COLORS, SPACIOUS, 16, false)

/** Dark emerald/pink theme for section breaks and accent slides. */
export const AURORA_THEME: Theme = makeSlideTheme(AURORA_COLORS, SPACIOUS, 20, true)

export const HUAWEI_THEME: Theme = makeSlideTheme(HUAWEI_COLORS, HUAWEI_SPACIOUS, 0, false)

/** Huawei keynote dark — charcoal ground with the same brand red for keynotes and product launches. */
export const HUAWEI_DARK_THEME: Theme = makeSlideTheme(HUAWEI_DARK_COLORS, HUAWEI_SPACIOUS, 0, true)

// Dense variants — the same palettes at the text-heavy Chinese scale, for decks
// that pack many blocks onto each slide. Radius stays a palette property (the
// Huawei flat design keeps 0 even dense).
export const DENSE_MIDNIGHT_THEME: Theme = makeSlideTheme(MIDNIGHT_COLORS, DENSE, 4, true)

export const DENSE_HUAWEI_THEME: Theme = makeSlideTheme(HUAWEI_COLORS, HUAWEI_DENSE, 0, false)

/** Theme used when a deck omits one. */
export const DEFAULT_SLIDE_THEME: Theme = MIDNIGHT_THEME

/** Applies a theme to slide content (installed by [DeckPlayer]). */
@memo
export function ProvideSlideTheme(theme: Theme, @memo content: () => void): void {
    withTheme(theme, content)
}

/** Projects the ambient theme onto preso's accessors — throws outside a scope. */
@memo
export function currentSlideTheme(): SlideTheme {
    return SlideTheme.fromTheme(AmbientTheme())
}
