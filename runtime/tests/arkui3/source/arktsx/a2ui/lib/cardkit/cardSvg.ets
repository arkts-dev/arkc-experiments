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
The cardkit SVG, on the wire.

[CardSvg] is the picture a card cell wants, the way [CardText] is the text one:
a leaf that takes the box it is given and fills it, instead of keeping the size
written in its own markup. An SVG shipped with `width="360" height="200"` and
dropped into a cell renders at 360x200 wherever the cell happens to be — centred,
so one wider than its cell hangs over its neighbour, and one taller leaves a band
of dead card above and below.

The ordinary [SVGImage] catalog component keeps its intrinsic size on purpose: it
is a picture in a document, sized by its author. A card cell is not a document —
it is a box the grid has already decided — so a card gets its own leaf.
*/

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    ImageFit,
    UseComponentInfo,
} from "arktsx.ui"
import {
    a2uiIdProps,
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
} from "../types"
import { currentDynamicValueResolver } from "../state"
import { CardImageStyle, CardSvgFromUrl as KitCardSvgFromUrl } from "./cardkit"

export function parseCardSvgFit(value: string): ImageFit | undefined {
    switch (value.toLowerCase()) {
        case "contain": return ImageFit.Contain
        case "cover": return ImageFit.Cover
        case "fill": return ImageFit.Fill
        case "none": return ImageFit.None
        case "scale-down": return ImageFit.ScaleDown
        default: return undefined
    }
}

export class CardSvgOptions extends CatalogComponentCommonOptions {
    /**
     * Required: where the drawing lives.
     *
     * Known before the drawing exists: the server leaves a stub at this url as
     * soon as the cell is placed and overwrites it in place when the illustration
     * is ready, so the client shows a stub and then the picture without any
     * update to this component.
     */
    url: DynamicString = ""
    /** Play the SVG's CSS `@keyframes`. Default false. */
    animated?: boolean
    /** How the picture meets the cell. Default "contain". */
    fit?: ImageFit

    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    static fromJSON(jsonElement: jsonx.JsonElement): CardSvgOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const common = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (common === undefined) return undefined
        const options = new CardSvgOptions(common.id)
        options.accessibility = common.accessibility
        options.weight = common.weight
        options.columnSpan = common.columnSpan
        options.rowSpan = common.rowSpan

        const url = jsonElement.tryGetElement("url")
        if (url === undefined) return undefined
        const parsed = DynamicParser.parseDynamicString(url)
        if (parsed === undefined) return undefined
        options.url = parsed

        const animated = jsonElement.tryGetElement("animated")
        if (animated !== undefined) {
            // Booleans arrive as one of two element types, not a single "boolean".
            if (animated.jsonType === jsonx.JsonType.JsonTrue || animated.jsonType === jsonx.JsonType.JsonFalse) {
                options.animated = animated.asBoolean()
            }
        }
        const fit = jsonElement.tryGetElement("fit")
        if (fit !== undefined && fit.jsonType === jsonx.JsonType.JsonString) {
            options.fit = parseCardSvgFit(fit.asString())
        }
        return options
    }
}

@memo
export function CardSvg(options: CardSvgOptions): void {
    const resolver = currentDynamicValueResolver()
    // The url, and nothing else: the cell fetches it, shows the stub that is
    // there now, and asks again until the drawing replaces it.
    const url: string = resolver.resolveDynamicString(options.url) ?? ""
    UseComponentInfo({ name: "CardSvg", properties: a2uiIdProps(options.id) })
    KitCardSvgFromUrl(url, {
        fit: options.fit,
        animated: options.animated,
    } as CardImageStyle)
}
