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
The cardkit choice, on the wire: several small feature buttons down a cell.

[ChoicePicker] is the document form of the same question — a group label and
chips that wrap onto as many lines as they need. A card cell is not a document.
The grid has already fixed the box, so a wrapping row has nowhere to wrap to: at
a cell's width each chip takes a line of its own and the group runs off the
bottom of the cell it was given.

So this lays the options down the cell instead, one button per line, sharing the
cell's height between them. Each button is the catalog's own [Button], so an
option is the same Material thing a [CardButton] is — filled when it is the
answer, outlined when it is not — and the label takes the button the way every
other label in a card takes its cell.

There is no `displayStyle` and no group label to speak of: a cell holds two or
three options, and the card's own text is already saying what the question is.
*/

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    MutableState,
    Repeat,
    rememberMutableState,
} from "arkui.incremental.runtime"
import {
    AmbientTheme,
    ButtonCornersType,
    Column,
    SizePolicy,
    TextAlignment,
} from "arktsx.ui"
import {
    Action,
    a2uiIdProps,
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    DynamicStringList,
    DynamicValueResolver,
    UseA2UIStyle,
} from "../types"
import { Button, ButtonOptions } from "../button"
import { cardButtonInk, CardButtonVariant, toButtonVariant } from "./cardButton"
import { ChoiceOption, ChoicePickerVariant, parseChoicePickerVariant } from "../choicepicker"
import { currentDynamicValueResolver } from "../state"
import { CardText as KitCardText, CardTextStyle } from "./cardkit"

/**
 * An option's tap, as an [Action].
 *
 * A card cell's options are the component's own business — they toggle a value
 * the component holds — so this is not a server action and not parsed from JSON:
 * it is the closure the option was built with, wearing the interface the button
 * takes. There is nothing to serialize, and nothing arrives from the wire.
 */
class ChoiceTapAction implements Action {
    private _tap: () => void

    constructor(tap: () => void) {
        this._tap = tap
    }

    invoke(_invoker: DynamicValueResolver): void {
        this._tap()
    }
}

export class CardChoiceOptions extends CatalogComponentCommonOptions {
    /** Required: the options, in the order they are laid down the cell. */
    options: ChoiceOption[] = []
    /** Required: the selected values, or the binding to write them to. */
    value: DynamicStringList = []
    /** One answer or several. Default mutually exclusive — a card usually asks. */
    variant?: ChoicePickerVariant
    /** Optional: what the group is asking. A cell is small; often left out. */
    label?: DynamicString

    constructor() {
        super()
    }

    constructor(id: string) {
        super(id)
    }

    static fromJSON(jsonElement: jsonx.JsonElement): CardChoiceOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const common = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (common === undefined) return undefined
        const options = new CardChoiceOptions(common.id)
        options.accessibility = common.accessibility
        options.weight = common.weight
        options.columnSpan = common.columnSpan
        options.rowSpan = common.rowSpan

        const optionsElement = jsonElement.tryGetElement("options")
        if (optionsElement === undefined || optionsElement.jsonType !== jsonx.JsonType.JsonArray) return undefined
        const parsed: ChoiceOption[] = []
        const array = optionsElement.asArray()
        for (let index = 0; index < array.length; index++) {
            const option = ChoiceOption.fromJSON(array[index])
            if (option === undefined) return undefined
            parsed.push(option)
        }
        options.options = parsed

        const value = jsonElement.tryGetElement("value")
        if (value !== undefined) {
            const parsedValue = DynamicParser.parseDynamicStringList(value)
            if (parsedValue !== undefined) {
                options.value = parsedValue
            } else {
                // A binding the parser cannot read costs the preselection, not the
                // component: without this the whole choice is dropped from the
                // surface and the card silently loses a cell.
                console.error(`[CardChoice] ignoring an unreadable value on ${options.id}`)
            }
        }

        const variant = jsonElement.tryGetElement("variant")
        if (variant !== undefined && variant.jsonType === jsonx.JsonType.JsonString) {
            options.variant = parseChoicePickerVariant(variant.asString())
        }

        const label = jsonElement.tryGetElement("label")
        if (label !== undefined) {
            const parsedLabel = DynamicParser.parseDynamicString(label)
            if (parsedLabel !== undefined) options.label = parsedLabel
        }
        return options
    }
}

@memo
export function CardChoice(options: CardChoiceOptions): void {
    const resolver = currentDynamicValueResolver()
    const label: string | undefined = options.label !== undefined
        ? resolver.resolveDynamicString(options.label!)
        : undefined
    const resolved: ChoiceOption[] = options.options
    const initial: string[] = resolver.resolveDynamicStringList(options.value) ?? []
    const selected: MutableState<string[]> = rememberMutableState<string[]>(initial)
    const isMultiple: boolean = options.variant === ChoicePickerVariant.MultipleSelection

    const updateSelection = (value: string, checked: boolean): void => {
        let next: string[]
        if (checked) {
            next = isMultiple && !selected.value.includes(value)
                ? [...selected.value, value]
                : [value]
        } else {
            next = selected.value.filter((entry: string): boolean => entry !== value)
        }
        selected.value = next
        resolver.updateDynamicStringList(options.value, next)
    }

    Column({
        sizePolicy: SizePolicy.Stretched,
        contentGap: AmbientTheme().spacing.sm,
    }) {
        UseA2UIStyle(options)
        if (label !== undefined) {
            KitCardText(label, { textAlign: TextAlignment.Start } as CardTextStyle)
        }
        Repeat(resolved.length, (index: int): void => {
            const option: ChoiceOption = resolved[index]
            const checked: boolean = selected.value.includes(option.value)
            const optionLabel: string = resolver.resolveDynamicString(option.label) ?? option.value
            const variant: CardButtonVariant = checked ? CardButtonVariant.Filled : CardButtonVariant.Outlined
            Button({
                id: `${options.id}-${index}`,
                variant: toButtonVariant(variant),
                fill: true,
                corners: ButtonCornersType.Rounded,
                // Every option carries the same weight, so the cell's height is
                // shared out evenly rather than by how long each label happens
                // to be — the buttons are the cell, not three boxes in it.
                weight: 1,
                action: new ChoiceTapAction((): void => {
                    updateSelection(option.value, !checked)
                }),
            } as ButtonOptions, @memo (): void => {
                KitCardText(optionLabel, {
                    textAlign: TextAlignment.Center,
                    color: cardButtonInk(variant, AmbientTheme().colors),
                } as CardTextStyle)
            })
        })
    }
}
