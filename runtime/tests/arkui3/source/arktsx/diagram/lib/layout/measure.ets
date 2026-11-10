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
    FontCollection,
    FontMgr,
    ParagraphBuilder,
    ParagraphStyle,
    Platform,
    TextStyle
} from "arktsx.graphics"

export interface TextSize {
    width: float
    height: float
}

export interface TextMeasurer {
    measureLine(text: string, fontSize: float): TextSize
}

// One FontCollection per process: skparagraph keeps per-collection typeface
// caches, so a collection per component would multiply native font caches.
// The default collection resolves families through the platform font manager,
// so text metrics follow the host's installed fonts. Callers that need
// machine-independent text install their own collection with
// `useFontCollection()` — the framework's, whose asset font manager resolves
// registered font files before the platform manager.
class FontRegistry {
    private static shared: FontCollection | undefined = undefined
    private static installed: FontCollection | undefined = undefined

    static use(collection: FontCollection): void {
        FontRegistry.installed = collection
    }

    static fontCollection(): FontCollection {
        const installed = FontRegistry.installed
        if (installed !== undefined) {
            return installed
        }
        if (FontRegistry.shared === undefined) {
            const collection = FontCollection.make()
            collection.setDefaultFontManager(FontMgr.defaultMgr(), "sans-serif")
            FontRegistry.shared = collection
        }
        return FontRegistry.shared!
    }
}

export function makeFontCollection(): FontCollection {
    return FontRegistry.fontCollection()
}

/**
 * Draw and measure every diagram created afterwards with [collection].
 *
 * Used by the headless golden tests, which install the framework's shared
 * collection so that font files they register are honoured and frames come out
 * identical on a CI runner whose installed fonts differ from the dev machine.
 * Diagrams then render through that collection's asset font manager instead of
 * whichever face the platform picks.
 */
export function useFontCollection(collection: FontCollection): void {
    FontRegistry.use(collection)
}

export class ParagraphTextMeasurer implements TextMeasurer {
    private fontCollection: FontCollection
    private textStyle: TextStyle
    constructor(fontCollection: FontCollection) {
        this.fontCollection = fontCollection
        this.textStyle = TextStyle.make()
        this.textStyle.setFontFamilies(Platform.defaultFontFamilies)
    }

    measureLine(text: string, fontSize: float): TextSize {
        this.textStyle.setFontSize(fontSize)
        const builder = ParagraphBuilder.make(ParagraphStyle.make(), this.fontCollection)
        const paragraph = builder.pushStyle(this.textStyle).addText(text).popStyle().build()
        builder.close()
        paragraph.layout(Infinity.toFloat())
        return { width: paragraph.longestLine, height: paragraph.height }
    }
}
