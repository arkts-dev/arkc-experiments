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

/**
 * Extended Row component — supports styles, expressions, event handlers.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import { remember } from 'arkui.incremental.runtime'
import { UseStyle, UseLayout, UseComponentInfo, ThemeStyle, Row as ArkRow, OrientedFlowStyle, SizePolicy } from "arktsx.ui"
import { a2uiIdProps, ComponentCommonOptions } from "../types"
import { parseStylesField } from "./common"
import { applyStylesFromJson } from "../styles/styleApplier"
import { parseStyles } from "../styles/styleParser"
import { WeightedFlowLayout, A2UIDirection, A2UIJustify, A2UIAlign, parseJustify, parseAlign } from "../layout"

export class ExtendedRowOptions extends ComponentCommonOptions {
    styles?: jsonx.JsonElement
    justify?: A2UIJustify
    align?: A2UIAlign
    itemMargin?: number
    wrap?: boolean

    constructor() {
        super()
    }

    static fromJSON(jsonElement: jsonx.JsonElement): ExtendedRowOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new ExtendedRowOptions()
        options.id = base.id
        options.accessibility = base.accessibility
        options.rawJson = jsonElement
        options.styles = parseStylesField(jsonElement)

        // Parse justify/align from inside styles (justifyContent/alignItems).
        if (options.styles !== undefined) {
            const justifyInStyles = options.styles!.tryGetElement("justifyContent")
            if (justifyInStyles !== undefined && justifyInStyles.jsonType === jsonx.JsonType.JsonString) {
                options.justify = parseJustify(justifyInStyles.asString())
            }
        }

        if (options.styles !== undefined) {
            const alignInStyles = options.styles!.tryGetElement("alignItems")
            if (alignInStyles !== undefined && alignInStyles.jsonType === jsonx.JsonType.JsonString) {
                options.align = parseAlign(alignInStyles.asString())
            }
        }

        const marginElem = jsonElement.tryGetElement("itemMargin")
        if (marginElem !== undefined && marginElem.jsonType === jsonx.JsonType.JsonNumber) {
            const val = marginElem.asDouble().toInt()
            options.itemMargin = val >= 0 ? val : 16  // negative falls back to spec default
        } else if (options.styles !== undefined) {
            const marginInStyles = options.styles!.tryGetElement("itemMargin")
            if (marginInStyles !== undefined && marginInStyles.jsonType === jsonx.JsonType.JsonNumber) {
                const val = marginInStyles.asDouble().toInt()
                options.itemMargin = val >= 0 ? val : 16  // negative falls back to spec default
            }
        }

        // Parse wrap: spec defines it as a string enum ("noWrap" | "wrap") inside styles,
        // but also accept boolean at top-level or inside styles for backward compatibility.
        const wrapElem = jsonElement.tryGetElement("wrap")
        if (wrapElem !== undefined) {
            if (wrapElem.jsonType === jsonx.JsonType.JsonString) {
                const val = wrapElem.asString().toLowerCase()
                options.wrap = val === "wrap" ? true : val === "nowrap" ? false : undefined
            } else if (wrapElem.jsonType === jsonx.JsonType.JsonTrue) {
                options.wrap = true
            } else if (wrapElem.jsonType === jsonx.JsonType.JsonFalse) {
                options.wrap = false
            }
        } else if (options.styles !== undefined) {
            const wrapInStyles = options.styles!.tryGetElement("wrap")
            if (wrapInStyles !== undefined) {
                if (wrapInStyles.jsonType === jsonx.JsonType.JsonString) {
                    const val = wrapInStyles.asString().toLowerCase()
                    options.wrap = val === "wrap" ? true : val === "nowrap" ? false : undefined
                } else if (wrapInStyles.jsonType === jsonx.JsonType.JsonTrue) {
                    options.wrap = true
                } else if (wrapInStyles.jsonType === jsonx.JsonType.JsonFalse) {
                    options.wrap = false
                }
            }
        }

        return options
    }
}

@memo
export function ExtendedRow(options: ExtendedRowOptions, @memo content?: () => void): void {
    const justify = options.justify ?? A2UIJustify.Start
    // Per spec: itemMargin does not apply when justifyContent is spaceAround/spaceBetween/spaceEvenly
    const isSpaceDistributed = justify === A2UIJustify.SpaceAround ||
                                justify === A2UIJustify.SpaceBetween ||
                                justify === A2UIJustify.SpaceEvenly
    const flowLayout: WeightedFlowLayout = remember(() => new WeightedFlowLayout(
        A2UIDirection.Horizontal,
        justify,
        options.align ?? A2UIAlign.Center,
        isSpaceDistributed ? 0 : (options.itemMargin ?? 16)
    ))
    ArkRow(ThemeStyle("Flow", "Row") as OrientedFlowStyle) {
        UseComponentInfo({ name: "Row", properties: a2uiIdProps(options.id) })
        UseLayout(flowLayout)
        UseStyle({
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Wrapped,
        })
        if (options.styles !== undefined) {
            try {
                applyStylesFromJson(options.styles!, false)
            } catch (e) {
                console.error("[ExtendedRow] applyStyles error: " + e)
            }
        }
        content?.()
    }
}
