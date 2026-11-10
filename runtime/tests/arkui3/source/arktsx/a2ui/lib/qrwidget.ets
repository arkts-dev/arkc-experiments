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
import { remember } from 'arkui.incremental.runtime'
import { QRCode, Style, UseComponentInfo } from "arktsx.ui"
import { CatalogComponentCommonOptions, DynamicParser, DynamicString } from "./types"
import { currentDynamicValueResolver } from "./state"

/**
 * QrWidget — leaf component that renders a QR code for the given text.
 * Emitted by the smarty generator as { component: 'QrWidget', text, width, height }.
 */
export class QrWidgetOptions extends CatalogComponentCommonOptions {
    text: DynamicString
    width: number = 200
    height: number = 200

    constructor() {
        super()
        this.text = ""
    }
    constructor(id: string, text: DynamicString) {
        super(id)
        this.text = text
    }

    static fromJSON(jsonElement: jsonx.JsonElement): QrWidgetOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        const textElem = jsonElement.tryGetElement("text")
        if (textElem === undefined) {
            return undefined
        }
        const text = DynamicParser.parseDynamicString(textElem)
        if (text === undefined) {
            return undefined
        }

        const options = new QrWidgetOptions(commonOptions.id, text)
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        const widthElem = jsonElement.tryGetElement("width")
        if (widthElem !== undefined && widthElem.jsonType === jsonx.JsonType.JsonNumber) {
            const widthValue = widthElem.asDouble()
            if (Number.isFinite(widthValue) && widthValue > 0) {
                options.width = widthValue
            }
        }
        const heightElem = jsonElement.tryGetElement("height")
        if (heightElem !== undefined && heightElem.jsonType === jsonx.JsonType.JsonNumber) {
            const heightValue = heightElem.asDouble()
            if (Number.isFinite(heightValue) && heightValue > 0) {
                options.height = heightValue
            }
        }

        return options
    }
}

@memo
export function QrWidget(options: QrWidgetOptions): void {
    const resolver = currentDynamicValueResolver()
    const text = resolver.resolveDynamicString(options.text) ?? ""
    const style: Style = remember(() => {
        const style: Style = {
            width: options.width,
            height: options.height,
        }
        return style
    })
    QRCode(text, style) {
        UseComponentInfo({ name: "QrWidget" })
    }
}
