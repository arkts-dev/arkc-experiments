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
The cardkit button, on the wire.

[CardButton] is the third of the cell-filling leaves, after [CardText] and
[CardSvg]: the catalog's [Button] sizes itself to its label, so dropped into a
grid cell it sits in a corner of the box rather than being the box. In a card the
button usually *is* the cell — the one thing the card is asking the reader to
press — so it takes the whole of it, with the tap area to match.

The label is a plain string here rather than a child component, because a button
whose label is a nested Text is a second thing to lay out inside a cell that has
exactly one job.
*/

import { memo } from 'arkui.incremental.runtime.annotations'
import { AmbientTheme, ButtonCornersType, Color, Colors, TextAlignment } from "arktsx.ui"
import {
    a2uiIdProps,
    ActionParser,
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    Action,
} from "../types"
import { Button, ButtonOptions, ButtonVariant } from "../button"
import { currentDynamicValueResolver } from "../state"
import { CardText as KitCardText, CardTextStyle } from "./cardkit"

/**
 * The card button's own variant vocabulary: the four Material button fills a card
 * can express, named for the card rather than for the document [Button].
 *
 * Kept in step with [ButtonVariant] — the generic button's enum — through
 * [toButtonVariant]. A card names *what* it wants (a filled answer, an outlined
 * secondary action), and that maps onto the renderer's enum only at the [Button]
 * boundary. The two enums are deliberately separate: the card has no "borderless"
 * and no unexpressed "default", so reaching for [ButtonVariant] in a card option
 * would carry meanings a card never uses.
 */
export enum CardButtonVariant {
    /** The accent fill with its own ink. Highest emphasis — at most one per card. */
    Filled,
    /** A container fill with its own ink. The mid emphasis, for the other actions. */
    Tonal,
    /** No fill, a hairline border, the label in the accent. */
    Outlined,
    /** No fill, no border, the label in the accent. The lowest emphasis. */
    Text,
}

/** Parses the wire's card-button variant string into [CardButtonVariant]. */
export function parseCardButtonVariant(value: string): CardButtonVariant | undefined {
    switch (value.toLowerCase()) {
        case "filled": return CardButtonVariant.Filled
        case "tonal": return CardButtonVariant.Tonal
        case "outlined": return CardButtonVariant.Outlined
        case "text": return CardButtonVariant.Text
        default: return undefined
    }
}

/** The generic [ButtonVariant] a [CardButtonVariant] renders as. */
export function toButtonVariant(variant: CardButtonVariant): ButtonVariant {
    switch (variant) {
        case CardButtonVariant.Tonal: return ButtonVariant.Tonal
        case CardButtonVariant.Outlined: return ButtonVariant.Outlined
        case CardButtonVariant.Text: return ButtonVariant.Default
        default: return ButtonVariant.Primary // Filled
    }
}

export class CardButtonOptions extends CatalogComponentCommonOptions {
    /** Required: the label drawn on the button. */
    label: DynamicString = ""
    /** Invoked on tap. */
    action?: Action
    /** Which Material button variant to draw. Default: the filled button, which
        is the highest emphasis and which a card should have at most one of. */
    variant?: CardButtonVariant

    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    static fromJSON(jsonElement: jsonx.JsonElement): CardButtonOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const common = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (common === undefined) return undefined
        const options = new CardButtonOptions(common.id)
        options.accessibility = common.accessibility
        options.weight = common.weight
        options.columnSpan = common.columnSpan
        options.rowSpan = common.rowSpan

        const label = jsonElement.tryGetElement("label")
        if (label === undefined) return undefined
        const parsed = DynamicParser.parseDynamicString(label)
        if (parsed === undefined) return undefined
        options.label = parsed

        const action = jsonElement.tryGetElement("action")
        if (action !== undefined) {
            options.action = ActionParser.parseAction(action)
        }

        const variant = jsonElement.tryGetElement("variant")
        if (variant !== undefined && variant.jsonType === jsonx.JsonType.JsonString) {
            options.variant = parseCardButtonVariant(variant.asString())
        }
        return options
    }
}

/*
The ink a label takes on each variant — the pair Material names for that variant,
read from the ambient theme so a card that has scoped the theme colours its own
buttons correctly.

A filled button's ink is the theme's `foreground.button`; a tonal button's is the
ink of the container it is filled with; an outlined or text button draws its label
in the accent, since it has no container to sit on. Stating the wrong one is not a
contrast failure you can see coming from the variant name — the label is simply
painted in a role that belongs to a different pair, which is how a filled button
ended up with a label in a container colour.
*/
export function cardButtonInk(variant: CardButtonVariant, colors: Colors): Color {
    switch (variant) {
        case CardButtonVariant.Tonal: return colors.container.onSecondary
        case CardButtonVariant.Outlined: return colors.base.primary
        case CardButtonVariant.Text: return colors.base.primary
        default: return colors.foreground.button
    }
}

@memo
export function CardButton(options: CardButtonOptions): void {
    // The catalog's own button, told to take the box. Going through it rather
    // than the cardkit's bare leaf is what keeps the M3 variant — the fill, the
    // foreground and the label's ink all come from the themed "Button" style,
    // which the leaf's plain Button does not apply.
    const resolver = currentDynamicValueResolver()
    const label: string = resolver.resolveDynamicString(options.label) ?? ""
    const variant: CardButtonVariant = options.variant ?? CardButtonVariant.Filled
    // The label is a [CardText], not a plain text: the button takes the cell it
    // is given, so the label has to take the button — growing its type to the
    // box instead of sitting at one size in the middle of it. The ink follows the
    // variant rather than the component, because each variant is a different pair
    // of roles and only one of them is `foreground.button`.
    Button({
        id: options.id,
        action: options.action,
        variant: toButtonVariant(variant),
        fill: true,
        corners: ButtonCornersType.Rounded,
        accessibility: options.accessibility,
    } as ButtonOptions, @memo () => {
        KitCardText(label, {
            textAlign: TextAlignment.Center,
            color: cardButtonInk(variant, AmbientTheme().colors),
        } as CardTextStyle)
    })
}
