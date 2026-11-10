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

/*
The M3-variant card, on the wire.

[Card] is the A2UI basic-catalog surface: it takes the width it is given and
wraps its content. [FixedCard] is the framework's extension of it, and exists for
the one thing a wrapping card cannot express — a card that occupies a definite
share of the area its host offers, so a stream of them pages rather than runs
together.

`percent` is measured against **that offer**, not the window: it becomes a
`"<n>%"` height spec, which the framework resolves through `heightPercent`
against the nearest bounded ancestor with paddings and offsets already removed
(see `getHeightForConstraints`). In the chat stream that ancestor is the message
slot — the scroll viewport less the list's padding — so 100% is exactly one slot
with the list's gaps left outside it, and the default 50% is half of one. Measuring against the window instead would
overflow any host that is not itself window-sized, which is how an earlier
card-height experiment managed to clip a card's submit button off the bottom of
the screen. The default is 100%: a card that states no share takes the whole
slot it was offered, and halves only when it asks to.

The variant paints the surface: `filled`/`elevated`/`outlined` sit on `surface`
and keep on-surface ink, `tonal` and `accented` fill with a container role and
recolour the content with its "on-" counterpart, and `inverse` flips to the
inverse surface. See [createA2UICardTheme] for the content theme a variant
carries into its children.
*/

import { memo } from 'arkui.incremental.runtime.annotations'
import { MutableState, rememberMutableState, scheduleCallback } from 'arkui.incremental.runtime'
import {
    Component,
    UseStyle,
    UseLayout,
    BoxLayout,
    ComponentNode,
    Constraints,
    AmbientTheme,
    Theme,
    ThemeStyle,
    withTheme,
    SizePolicy,
    HorizontalAlignment,
    VerticalAlignment,
    Container,
    indents,
    roundedCorners,
    shadow,
    stroke,
    Color,
    Colors,
    AmbientThemeState,
    resolveSvgRoleColor,
    Text as ArkText
} from "arktsx.ui"
import {
    CatalogComponentCommonOptions,
    UseA2UIStyle
} from "../types"
import { ThemeCSSParser, ThemeMaker } from "../a2uiThemeMaker"
import { createA2UICardTheme } from "../a2uiTheme"

/** Material 3 surface variants a FixedCard can express. */
export enum CardVariant {
    Filled = "filled",
    Tonal = "tonal",
    Elevated = "elevated",
    Outlined = "outlined",
    Inverse = "inverse",
    Accented = "accented",
    /**
     * A card as a sheet: it paints its container role at an alpha, so the ground
     * it stands on — a gradient, a photograph — reads through it. Every other
     * kind is a slab, and cards of slabs over a picture hide the picture.
     *
     * Not a Material kind, like [Tonal] and [Inverse]: Material has no card
     * variant with transparency in it. It is this app's own, and the alpha below
     * is what keeps a translucent card's ink as legible as an opaque one's — the
     * container is still most of what the text sits on.
     */
    Translucent = "translucent",
}

/** How much of a [CardVariant.Translucent] card is its own container. */
const TRANSLUCENT_ALPHA: number = 0xCC

export function parseCardVariant(value: string): CardVariant | undefined {
    switch (value.toLowerCase()) {
        case "filled": return CardVariant.Filled
        case "tonal": return CardVariant.Tonal
        case "elevated": return CardVariant.Elevated
        case "outlined": return CardVariant.Outlined
        case "inverse": return CardVariant.Inverse
        case "accented": return CardVariant.Accented
        case "translucent": return CardVariant.Translucent
        default: return undefined
    }
}

/** Resolve a symbolic M3 role to a Color, falling back to transparent when absent. */
function roleColor(name: string, colors: Colors | undefined): Color {
    if (colors === undefined) return Color.Transparent
    return resolveSvgRoleColor(name, colors) ?? Color.Transparent
}

/** Resolve a symbolic M3 role to a Color, or undefined when absent/unknown. */
function roleColorOrUndefined(name: string, colors: Colors | undefined): Color | undefined {
    if (colors === undefined) return undefined
    return resolveSvgRoleColor(name, colors)
}

/** The share of the offered area a FixedCard takes when `percent` is not given. */
const DEFAULT_PERCENT: number = 100

export class FixedCardOptions extends CatalogComponentCommonOptions {
    /** The M3 surface variant. Required — a FixedCard has no unexpressed default. */
    variant: CardVariant = CardVariant.Filled
    /** Share of the offered height, in percent. Default 100 — the whole slot. */
    percent?: number

    constructor() {
        super()
    }
    constructor(id: string) {
        super(id)
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): FixedCardOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        const options = new FixedCardOptions(commonOptions.id)
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        const variantElem = jsonElement.tryGetElement("variant")
        if (variantElem !== undefined && variantElem.jsonType === jsonx.JsonType.JsonString) {
            const variant = parseCardVariant(variantElem.asString())
            if (variant !== undefined) {
                options.variant = variant
            }
        }

        const percentElem = jsonElement.tryGetElement("percent")
        if (percentElem !== undefined && percentElem.jsonType === jsonx.JsonType.JsonNumber) {
            const percent = percentElem.asDouble()
            if (percent > 0) {
                options.percent = percent
            }
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

/**
 * Pins a root card to the height it resolves against the slot it is offered.
 *
 * The outer card of a surface is the only one handed an *unbounded* height: its
 * host (the chat) measures messages inside a scroll, so the card's `"<n>%"`
 * height resolves through `closestParentMaxHeight` on every measure, and a
 * streamed card re-measures as its cells arrive. The chat's height animation then
 * reads a stale, partial height out of that churn. An inner card is not affected —
 * its `CardGrid` hands it a *fixed* cell, which is already definite.
 *
 * The first measure that sees an unbounded offer captures the resolved height and
 * pins it, so the root card becomes a definite size (what an inner card gets from
 * its cell) instead of re-deriving from the streaming content. Inner cards keep
 * the `"<n>%"` path: their offer is always finite, so the pin is skipped.
 */
class FixedCardLayout extends BoxLayout {
    private readonly cardHeight: MutableState<number>

    constructor(cardHeight: MutableState<number>) {
        super()
        this.cardHeight = cardHeight
    }

    override measure(node: ComponentNode, constraints: Constraints): void {
        super.measure(node, constraints)
        // Write the pinned height off the measure pass, exactly as `sendOnBoundsChanged`
        // does: mutating reactive state mid-layout would re-enter the layout from
        // inside itself. The guard keeps a settled card from re-scheduling every frame.
        if (!isFinite(constraints.maxHeight) && node.boxHeight > 0 && this.cardHeight.value !== node.boxHeight) {
            const resolved = node.boxHeight
            scheduleCallback(() => {
                this.cardHeight.value = resolved
            })
        }
    }
}

@memo
export function FixedCard(
    options: FixedCardOptions,
    @memo
    content?: () => void
): void {
    UseA2UIStyle(options)

    const colors = AmbientThemeState()?.value?.colors
    const isDark = AmbientThemeState()?.value?.isDark ?? false

    // `variantFill` paints the container chrome; `variantOnColor` is the
    // "on-<container>" counterpart that recolours the card's content. Surface
    // variants sit on `surface` and keep the regular on-surface text, so they
    // leave `variantOnColor` undefined.
    let variantFill: Color | undefined = undefined
    let variantOnColor: Color | undefined = undefined
    const variant = options.variant
    // Material's three card kinds differ by *container tone* first and border or
    // shadow second, and this palette has the ladder to express that: the page is
    // `Surface`, a card is `SurfaceContainerLow`, and `SurfaceContainer` is a rung
    // above a card. Material names the top rung `SurfaceContainerHighest`; this
    // theme stops one short of it, so `Filled` takes the highest rung that exists.
    //
    // `Tonal`, `Inverse` and the parked `Accented` are *not* Material card kinds —
    // `secondaryContainer` is a button fill and `inverseSurface` belongs to
    // snackbars and tooltips. They are deliberate extensions of this app's own.
    if (variant === CardVariant.Tonal) {
        variantFill = roleColor('secondary-container', colors)
        variantOnColor = roleColorOrUndefined('on-secondary-container', colors)
    } else if (variant === CardVariant.Elevated) {
        variantFill = roleColor('surface', colors)
    } else if (variant === CardVariant.Outlined) {
        // A *filled* surface with a hairline — not a hole. Material puts an
        // outlined card on the base surface (the page rung), which is what
        // separates it from an elevated card beside it; and an outlined card that
        // paints nothing at all shows whatever is behind it, including a card's
        // own background picture, directly under its text.
        variantFill = roleColor('background', colors)
    } else if (variant === CardVariant.Translucent) {
        // The container role, at an alpha: the ground shows through, and the ink
        // still has the container to sit on.
        variantFill = roleColor('surface', colors).withAlpha(TRANSLUCENT_ALPHA.toInt())
    } else if (variant === CardVariant.Inverse) {
        variantFill = roleColor('inverse-surface', colors)
        variantOnColor = roleColorOrUndefined('inverse-on-surface', colors)
    } else if (variant === CardVariant.Accented) {
        variantFill = roleColor('tertiary-container', colors)
        variantOnColor = roleColorOrUndefined('on-tertiary-container', colors)
    } else {
        variantFill = roleColor('plate', colors)
    }

    const percent: number = options.percent ?? DEFAULT_PERCENT
    // The scoped theme carries the variant's own surface, so children that paint
    // one (chips, nested containers) sit on the card instead of on the ambient
    // background.
    const cardSurface: Color | undefined = variantFill

    // The root card's resolved height, captured once it has been measured against
    // an unbounded offer. See FixedCardLayout. Until then the card uses the
    // "<n>%" spec as before; once pinned it is a definite height and no longer
    // re-derives from the streaming content.
    const cardHeight = rememberMutableState<number>(0)

    Container(
        ThemeStyle("Card") // standard themed style for Card
    ) {
        UseStyle({
            widthPolicy: SizePolicy.Stretched,
            // A "<n>%" height spec resolves against the offered height — see the
            // file header for why that is the slot and not the window. Once the
            // resolved height has been captured the card is pinned to it as a
            // fixed height, so streaming re-measures cannot shrink it back to a
            // partial content.
            heightSpec: cardHeight.value > 0 ? undefined : `${percent}%`,
            height: cardHeight.value > 0 ? cardHeight.value : undefined,
            backgroundColor: variantFill,
            foreground: variantOnColor,
            stroke: variant === CardVariant.Outlined ? stroke(1, roleColor('outline-variant', colors)) : undefined,
            // Level 1: Material's elevated card is a lifted surface, not a floating one.
            shadow: variant === CardVariant.Elevated ? shadow(1, Color.Black) : undefined,
            horizontalAlignment: HorizontalAlignment.Start,
            verticalAlignment: VerticalAlignment.Top,
        })
        UseLayout(new FixedCardLayout(cardHeight))
        withTheme(createA2UICardTheme(colors, isDark, variantOnColor, cardSurface), () => { content?.() })
    }
}
