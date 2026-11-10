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

import { memo } from 'arkui.incremental.runtime.annotations'
import { rememberMutableState, RunEffect } from 'arkui.incremental.runtime'
import {
    Alignment,
    Color,
    Colors,
    Component,
    Container,
    ThemeStyle,
    UseLayout,
    UseStyle,
    ZStack,
    UseComponentInfo,
    SizePolicy,
    ImageFit,
    LinearGradient,
    GradientDirection,
    AmbientThemeState,
    resolveSvgRoleColor,
} from "arktsx.ui"
import { a2uiIdProps, CatalogComponentCommonOptions, UseA2UIStyle } from "./types"
import { CardImageFromUrl as KitCardImageFromUrl, CardImageStyle } from "./cardkit/cardkit"
import { A2UIAlign, A2UIDirection, A2UIJustify, WeightedFlowLayout } from "./layout"
import { dominantHueFromUrl, harmonizeFill } from "./harmonize"

/** Background kinds accepted on the wire; an unknown kind degrades to gradient. */
export enum BackgroundKind {
    None = "none",
    Gradient = "gradient",
    Aurora = "aurora",
    Fluid = "fluid",
    Image = "image",
}

function parseBackgroundKind(value: string | undefined): BackgroundKind {
    switch (value) {
        case "none": return BackgroundKind.None
        case "gradient": return BackgroundKind.Gradient
        case "aurora": return BackgroundKind.Aurora
        case "fluid": return BackgroundKind.Fluid
        case "image": return BackgroundKind.Image
        default: return BackgroundKind.Gradient
    }
}

function mapImageFit(value: string | undefined): ImageFit {
    switch (value) {
        case "contain": return ImageFit.Contain
        case "cover": return ImageFit.Cover
        case "fill": return ImageFit.Fill
        case "none": return ImageFit.None
        default: return ImageFit.Cover
    }
}

export class BackgroundOptions extends CatalogComponentCommonOptions {
    /** Background kind: none | gradient | aurora | fluid | image. */
    background?: string = "none"
    /** Raster asset url for background: "image" (ignored by other kinds). */
    image?: string = ""
    /** "cover" (default, full-bleed crop) or "contain" (letterboxes). A plate
     *  is the card's ground, so it fills: Contain left a small letterboxed
     *  picture floating on the gradient with the text on the exposed gradient. */
    imageFit?: string = "cover"

    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    static fromJSON(jsonElement: jsonx.JsonElement): BackgroundOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) return undefined

        const options = new BackgroundOptions(commonOptions.id)
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        const backgroundElem = jsonElement.tryGetElement("background")
        if (backgroundElem !== undefined && backgroundElem.jsonType === jsonx.JsonType.JsonString) {
            options.background = backgroundElem.asString()
        }
        const imageElem = jsonElement.tryGetElement("image")
        if (imageElem !== undefined && imageElem.jsonType === jsonx.JsonType.JsonString) {
            options.image = imageElem.asString()
        }
        const fitElem = jsonElement.tryGetElement("imageFit")
        if (fitElem !== undefined && fitElem.jsonType === jsonx.JsonType.JsonString) {
            options.imageFit = fitElem.asString()
        }
        return options
    }
}

/** Resolve a symbolic M3 role to a Color, falling back to transparent when absent. */
function roleColor(name: string, colors: Colors | undefined): Color {
    if (colors === undefined) return Color.Transparent
    return resolveSvgRoleColor(name, colors) ?? Color.Transparent
}

/** The theme's scrim — the dark neutral tier a photograph is covered with before
 *  text is written on it. Read from [Colors.scrim] directly: the role resolver
 *  ([resolveSvgRoleColor]) has no `scrim` case, so `roleColor('scrim')` resolves
 *  transparent and a pictured card is never dimmed. */
function scrimColor(colors: Colors | undefined): Color {
    if (colors === undefined) return Color.Transparent
    return colors.scrim.color
}

/**
 * Build the themed gradient for a kind. Uses `tertiary`/`tertiary-container` as
 * the lead role so an ExtendedCard background reads as an accent, per M3.
 */
function themedGradient(kind: BackgroundKind, colors: Colors | undefined, alpha: number = 1): LinearGradient | undefined {
    if (kind === BackgroundKind.None || colors === undefined) return undefined
    // `alpha` turns the same recipe into a *tint*: over a photograph the stops
    // are mixed with what is behind them, which is how a card's colours reach a
    // picture without repainting it. At 1 they are the ground itself.
    const mix = (name: string): Color => roleColor(name, colors).withAlpha((255 * alpha).toInt())

    if (kind === BackgroundKind.Aurora) {
        return LinearGradient.makeForDirection(
            GradientDirection.LeftTop,
            [mix('tertiary'), mix('primary')],
        )
    }
    if (kind === BackgroundKind.Fluid) {
        return LinearGradient.makeForDirection(
            GradientDirection.LeftBottom,
            [mix('tertiary-container'), mix('surface'), mix('primary-container')],
        )
    }
    return LinearGradient.makeForDirection(
        GradientDirection.LeftTop,
        [mix('tertiary-container'), mix('primary-container')],
    )
}

/** How much of the kind's gradient shows over the ground — a photograph *or* the
 *  card's own variant fill. A wash, not a repaint: at this alpha the ground still
 *  reads through, which is what keeps a card's type visible under its gradient. */
const GROUND_TINT_ALPHA: number = 0.35

/** How much of the kind's gradient shows over a card with *no* picture. A picture
 *  earns the full tint above (the harmonized accent); a plain card is an honest
 *  fill first, so its gradient is only a whisper — enough to tell the kinds apart,
 *  not enough to read as a coloured ground. */
const GROUND_DECORATION_ALPHA: number = 0.12

/** The scrim a pictured card's text sits on, as alpha of the `scrim` role. 0xA0 is
 *  the billboard's value and keeps the light on-surface ink above 4.5:1 over a
 *  bright photo (measured: a white text band needs the scrim to hold ~0.52; 0xA0
 *  is that with margin). This is the whole of "writing on a photo": a dark neutral
 *  wash and the light ink that pairs with it, both seed-derived, both neutral, so
 *  neither depends on which accent palettes the scheme selected. */
const PHOTO_SCRIM_ALPHA: int = 0xA0

/** A single-colour tint as a two-stop gradient, so it rides the same paint path
 *  as the kind's gradient rather than needing a second one. */
function solidGradient(color: Color, alpha: number): LinearGradient {
    const tint = color.withAlpha((255 * alpha).toInt())
    return LinearGradient.makeForDirection(GradientDirection.LeftTop, [tint, tint])
}

/*
The layer a card's content sits on, and the only piece of the background that
paints: a colour and, when the card asked for one, a gradient over it.

Both are painted by *this* node rather than by a sibling layer of its own, so the
ground cannot be lost to a composition the lambda declines to re-run — a sibling
ground emitted beside the content simply never appeared, because the lambda that
would have emitted it recomputed once with no gradient resolved and never again
(see [cardGroundStack] for why). Painting the ground on the node that holds the
content costs nothing — a component paints its own shape before its children —
and cannot be lost.

`color` is also the switch: a component's shape, gradient included, is drawn only
when its colour has alpha (`drawer.ets:175`, and `style.ets:499` maps
`backgroundColor` onto that colour), so a gradient with no colour paints nothing.
*/
@memo
function cardGround(color: Color, gradient: LinearGradient | undefined, @memo content?: () => void): void {
    Component(ThemeStyle("Container"), () => {
        UseLayout(new WeightedFlowLayout(A2UIDirection.Vertical, A2UIJustify.Stretch, A2UIAlign.Start, 0))
        UseStyle({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            color,
            gradient,
        })
        if (content !== undefined) content()
    })
}

@memo
export function Background(options: BackgroundOptions, @memo content?: () => void): void {
    UseA2UIStyle(options)
    UseComponentInfo({ name: "Background", properties: a2uiIdProps(options.id) })

    const kind = parseBackgroundKind(options.background)
    const image = options.image ?? ""
    const imageFit = mapImageFit(options.imageFit)
    const colors = AmbientThemeState()?.value?.colors
    const gradient = themedGradient(kind, colors)
    if (kind !== BackgroundKind.None && colors === undefined) {
        // A kind was asked for and there is no theme to resolve it against: the
        // layer below would paint nothing, which is exactly what a missing
        // gradient looks like. Say so rather than painting silently.
        console.error(`[Background] ${options.id} asked for "${options.background}" with no theme in scope`)
    }

    const pictured = kind === BackgroundKind.Image && image.length > 0
    const ground = pictured || gradient !== undefined

    // The photo's dominant hue, extracted once off the render loop and rotated
    // toward the scheme at paint time. It is what turns a fixed accent into a
    // harmonized one; until the decode lands (or when it fails) the kind's
    // gradient stands in below.
    const imageHue = rememberMutableState<double | undefined>(undefined)
    RunEffect(image, (url: string): void => {
        if (url.length === 0) {
            imageHue.value = undefined
            return
        }
        dominantHueFromUrl(url).then((hue: double): void => {
            imageHue.value = hue
        }).catch((err: Error): void => {
            console.error(`[Background] dominant hue failed for ${url}: ${err}`)
            imageHue.value = undefined
        })
    })

    // The ground paints one base colour. Over a photograph it is the scrim, so
    // the picture — not a slab of surface — shows through; over nothing it is
    // the card's own variant fill. `surface` here resolves against the *scoped*
    // card theme, where the variant has baked its fill into the background roles,
    // so a filled card grounds on its plate, an outlined card on its background,
    // and so on. Over either ground the kind's gradient is the same translucent
    // tint, so the card's type stays visible under the decoration exactly as it
    // stays visible under a picture.
    const fill: Color = pictured
        ? scrimColor(colors).withAlpha(PHOTO_SCRIM_ALPHA)
        : (ground ? roleColor('surface', colors) : Color.Transparent)
    let paint: LinearGradient | undefined = ground
        ? themedGradient(kind, colors, pictured ? GROUND_TINT_ALPHA : GROUND_DECORATION_ALPHA)
        : undefined
    if (pictured && colors !== undefined && imageHue.value !== undefined) {
        // The harmonized accent replaces the fixed gradient tint once the photo's
        // hue is known: the card belongs to the scheme and still reads as the
        // photo. The scrim (the `fill`) is unchanged — contrast stays its job.
        const accent = harmonizeFill(
            imageHue.value!,
            roleColor('primary', colors),
            roleColor('tertiary-container', colors),
        )
        paint = solidGradient(accent, GROUND_TINT_ALPHA)
    }

    cardGroundStack(pictured ? image : "", imageFit, fill, paint, content)
}

/*
The stack itself: the picture's box, the ground over it, and the content on top.

Every value it needs arrives as a **parameter**, and that is the whole point of
the function existing. A memo lambda is only recomputed when something it reads
is tracked, and only a memo function's parameters (and reactive state) are
tracked — a local computed in the enclosing body is a plain value the lambda
captures once and never notices changing. This stack used to be written inline in
[Background], reading the locals `pictured`, `image` and `gradient` directly, and
it recomputed exactly once: the picture's box was laid out at the right size and
the leaf inside it was never emitted, so a photograph patched onto a background
after the fact — which is every photograph this component ever receives — never
appeared, while the node log showed the component re-rendering with the url in
hand. Passing the values in as parameters subscribes the stack to them.

The box is always emitted, and the leaf inside it emits itself or nothing. A
picture emitted only when the url is known would be dropped instead: the sibling
ground would shift into its place.
*/
@memo
function cardGroundStack(
    picture: string,
    imageFit: ImageFit,
    fill: Color,
    paint: LinearGradient | undefined,
    @memo content?: () => void,
): void {
    ZStack({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.StartTop,
        // The stack owns the ground, so it owns the clip: a full-bleed picture
        // would otherwise draw square corners straight over the card's rounding.
        clippable: true,
        // And it owns the rounding, for the same reason: a clip is only as round
        // as the box doing the clipping, so a square stack would clip the picture
        // to a square and let its corners sit over the card's. The radius is the
        // card's own, read from the theme rather than written here, so a plate and
        // the card holding it always agree — including on a nested card, whose
        // corner this Background has no other way to know.
        corners: ThemeStyle("Card").corners,
    }) {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            KitCardImageFromUrl(picture, { fit: imageFit } as CardImageStyle)
        }
        cardGround(fill, paint, content)
    }
}
