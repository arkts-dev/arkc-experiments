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
The cardkit photograph, on the wire.

[CardSvg] is a drawing the server makes from a description; this is a picture
that already exists somewhere — a photo found by a search, handed to the card as
a url. The difference shows in the plumbing: nothing is generated, so there is no
stub to wait behind and no second frame to reveal the picture; the cell simply
loads the url.

The leaf underneath is the same [CardImage] a card cell has always had, so the
picture fills the box the grid gave it. That is the whole reason this component
exists rather than a plain [Image]: a document image keeps the size of its own
file, and a card cell is a box the grid has already decided.
*/

import { memo } from 'arkui.incremental.runtime.annotations'
import { ImageFit, UseComponentInfo } from "arktsx.ui"
import {
    a2uiIdProps,
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
} from "../types"
import { currentDynamicValueResolver } from "../state"
import { CardImageStyle, CardImageFromUrl as KitCardImageFromUrl } from "./cardkit"

export class CardImageOptions extends CatalogComponentCommonOptions {
    /** Required: where the picture is. */
    url: DynamicString = ""
    /** How the picture meets the cell. Default "cover" — a photograph fills the
        cell and is cropped to it, which is what a found photo wants; "contain"
        leaves bands where the aspect does not match. */
    fit?: ImageFit

    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    static fromJSON(jsonElement: jsonx.JsonElement): CardImageOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const common = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (common === undefined) return undefined
        const options = new CardImageOptions(common.id)
        options.accessibility = common.accessibility
        options.weight = common.weight
        options.columnSpan = common.columnSpan
        options.rowSpan = common.rowSpan

        const url = jsonElement.tryGetElement("url")
        if (url === undefined) return undefined
        const parsed = DynamicParser.parseDynamicString(url)
        if (parsed === undefined) return undefined
        options.url = parsed

        const fit = jsonElement.tryGetElement("fit")
        if (fit !== undefined && fit.jsonType === jsonx.JsonType.JsonString) {
            options.fit = parseCardImageFit(fit.asString())
        }
        return options
    }
}

/** The catalog's `fit` spellings, the same five the basic Image component takes. */
export function parseCardImageFit(value: string): ImageFit | undefined {
    switch (value.toLowerCase()) {
        case "contain": return ImageFit.Contain
        case "cover": return ImageFit.Cover
        case "fill": return ImageFit.Fill
        case "none": return ImageFit.None
        case "scale-down": return ImageFit.ScaleDown
        default: return undefined
    }
}

@memo
export function CardImage(options: CardImageOptions): void {
    const resolver = currentDynamicValueResolver()
    // The url, and nothing else: the search that fills it runs on the server,
    // and until it lands there is nothing at this url to paint. The leaf asks
    // again on its own until there is.
    const url: string = resolver.resolveDynamicString(options.url) ?? ""
    UseComponentInfo({ name: "CardImage", hint: url, properties: a2uiIdProps(options.id) })
    KitCardImageFromUrl(url, {
        fit: options.fit ?? ImageFit.Cover,
    } as CardImageStyle)
}
