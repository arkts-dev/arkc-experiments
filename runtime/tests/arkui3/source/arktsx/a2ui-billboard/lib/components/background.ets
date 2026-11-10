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
import { Container, ImageFit, SizePolicy, ZStack } from "arktsx.ui"
import { ComponentCommonOptions } from "arktsx.a2ui"
import { currentSlideTheme, ImageBackground, PresoBackgroundKind, parseBackgroundKind, SlideBackground } from "arktsx.preso"

// Full-bleed backdrops: preso's themed gradient, animated SKSL shader
// (aurora/fluid loop forever — made for always-on screens), and raster image
// backdrops (cover art, brand marks).

export class BillboardBackgroundOptions extends ComponentCommonOptions {
    background: string = "none"
    /** Raster asset url for background: "image" (ignored by other kinds). */
    image: string = ""
    /** "contain" (default, letterboxes) or "cover" (full-bleed crop). */
    imageFit: string = "contain"
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardBackgroundOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardBackgroundOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const kindElem = jsonElement.tryGetElement("background")
        if (kindElem === undefined) {
            // extended-protocol alias, same meaning as the preso wire name
            const kindAliasElem = jsonElement.tryGetElement("kind")
            if (kindAliasElem !== undefined && kindAliasElem.jsonType === jsonx.JsonType.JsonString) options.background = kindAliasElem.asString()
        } else if (kindElem.jsonType === jsonx.JsonType.JsonString) {
            options.background = kindElem.asString()
        }
        const imageElem = jsonElement.tryGetElement("image")
        if (imageElem !== undefined && imageElem.jsonType === jsonx.JsonType.JsonString) options.image = imageElem.asString()
        const fitElem = jsonElement.tryGetElement("imageFit")
        if (fitElem !== undefined && fitElem.jsonType === jsonx.JsonType.JsonString) options.imageFit = fitElem.asString()
        return options
    }
}

@memo
export function BillboardBackground(options: BillboardBackgroundOptions, @memo content?: () => void): void {
    // LLM-generated data must not kill the surface: preso's parser throws on
    // unknown kind names — degrade to gradient instead of failing the render.
    let kind: PresoBackgroundKind = PresoBackgroundKind.Gradient
    try { kind = parseBackgroundKind(options.background) } catch (_) {}
    if (kind == PresoBackgroundKind.Image && options.image.length > 0) {
        // ImageBackground rides no kind enum — scaffolds call it directly.
        // A scrim sits between the image and the content so the text on top
        // stays readable even over a bright or busy photograph (the contrast
        // gate). The role, not a literal: the veil is the neutral palette's
        // darkest tone, so it darkens the photograph without tinting it, and a
        // theme can decide how much of it to lay down.
        const theme = currentSlideTheme()
        ImageBackground(options.image, @memo () => {
            ZStack({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    backgroundColor: theme.scrim.withAlpha(0xA0),
                }) {}
                Container({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Stretched }) {
                    if (content !== undefined) content()
                }
            }
        }, options.imageFit === "cover" ? ImageFit.Cover : ImageFit.Contain)
    } else {
        SlideBackground(kind, content ?? @memo () => {})
    }
}
