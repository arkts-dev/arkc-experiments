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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    Repeat,
    rememberMutableState,
    MutableState
} from "arkui.incremental.runtime"
import {
    Component,
    UseStyle,
    OnClick,
    UseLayout,
    ComponentNode,
    SizePolicy,
    indents,
    Container,
    BoxLayout,
    Layout,
    Constraints,
    setNodeSize,
    Column,
    Row,
    Text as ArkText,
    TextStyle,
    Button as ArkButton,
    ButtonViewType,
    CheckBox as ArkCheckBox,
    Color,
    stroke,
    roundedCorners,
    appendDefinedStyle,
    Style,
    ThemeStyle,
    AmbientTheme
} from "arktsx.ui"
import {
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicStringList,
    DynamicString,
    DynamicTypeChecker,
    UseA2UIStyle
} from "./types"
import {
    currentDynamicValueResolver
} from "./state"

export enum ChoicePickerVariant {
    MultipleSelection,
    MutuallyExclusive
}

export enum ChoicePickerDisplayStyle {
    Checkbox,
    Chips
}

/** Standalone enum parsing functions */
export function parseChoicePickerVariant(value: string): ChoicePickerVariant | undefined {
    switch (value.toLowerCase()) {
        case "multipleselection": return ChoicePickerVariant.MultipleSelection
        case "mutuallyexclusive": return ChoicePickerVariant.MutuallyExclusive
        default: return undefined
    }
}

export function parseChoicePickerDisplayStyle(value: string): ChoicePickerDisplayStyle | undefined {
    switch (value.toLowerCase()) {
        case "checkbox": return ChoicePickerDisplayStyle.Checkbox
        case "chips": return ChoicePickerDisplayStyle.Chips
        default: return undefined
    }
}

/**
 * EXPERIMENTAL: Simplified wrapping row layout for chips.
 * Children are arranged horizontally and wrap to next line when space is exhausted.
 * This is a minimal implementation focused on the ChoicePicker chips use case.
 *
 * TODO: Add vertical alignment options for lines (start, center, end)
 * TODO: Add horizontal alignment options for items within lines
 * TODO: Optimize performance for large numbers of children
 * TODO: Add support for minimum/maximum line widths
 * TODO: Consider moving to general layout system when mature
 */
class ChipsLayout extends BoxLayout {
    readonly gap: number

    constructor(gap: number = 0) {
        super()
        this.gap = gap
        if (!isFinite(gap) || (gap < 0)) throw new Error("unexpected gap: " + gap)
    }

    protected override measureChildren(node: ComponentNode, constraints: Constraints, children: readonly ComponentNode[], width: number, height: number): void {
        const padding = node.style.padding
        const availableWidth = (node.style.widthPolicy === SizePolicy.Wrapped)
            ? constraints.maxWidth
            : width

        const effectiveWidth = availableWidth - padding.amountByX

        // Create child constraints
        const childConstraints = Constraints.someThatFitsWithOffset(constraints, padding.amountByX, padding.amountByY)
            .withWidthBounds(0, effectiveWidth)
            .withHeightBounds(0, constraints.maxHeight - padding.amountByY)

        // Measure all children and simulate wrapping to calculate dimensions
        let currentLineWidth: number = 0
        let totalHeight: number = 0
        let maxLineWidth: number = 0
        let currentLineHeight: number = 0

        for (const child of children) {
            if (!child.style.visible) continue

            this.measureChild(child, childConstraints)
            const childWidth = child.boxWidth
            const childHeight = child.boxHeight

            // Check if we need to wrap
            if (childWidth > 0 && currentLineWidth > 0) {
                const requiredWidth = currentLineWidth + this.gap + childWidth
                if (requiredWidth > effectiveWidth) {
                    // Move to next line
                    totalHeight += currentLineHeight
                    if (currentLineHeight > 0) totalHeight += this.gap
                    maxLineWidth = Math.max(maxLineWidth, currentLineWidth)
                    currentLineWidth = 0
                    currentLineHeight = 0
                }
            }

            // Add to current line
            if (childWidth > 0) {
                currentLineWidth += childWidth
                if (currentLineWidth > 0) currentLineWidth += this.gap
            }
            currentLineHeight = Math.max(currentLineHeight, childHeight)
        }

        // Don't forget the last line
        totalHeight += currentLineHeight
        maxLineWidth = Math.max(maxLineWidth, currentLineWidth)

        // Calculate final container size
        const finalWidth = node.style.widthPolicy === SizePolicy.Wrapped
            ? constraints.clampWidth(maxLineWidth + padding.amountByX)
            : width

        const finalHeight = node.style.heightPolicy === SizePolicy.Wrapped
            ? constraints.clampHeight(totalHeight + padding.amountByY)
            : height

        setNodeSize(node, finalWidth, finalHeight)
    }

    protected override layoutChildren(node: ComponentNode, children: readonly ComponentNode[], x: number, y: number, width: number, height: number): void {
        const padding = node.style.padding
        const availableWidth = width - padding.amountByX

        let currentX: number = x
        let currentY: number = y
        let lineHeight: number = 0

        for (let index = 0; index < children.length; index++) {
            const child = children[index]
            if (!child.style.visible) continue

            const childWidth: number = child.boxWidth
            const childHeight: number = child.boxHeight

            // Check if we need to wrap to next line
            if (childWidth > 0 && currentX > x) {
                const requiredWidth: number = currentX - x + childWidth
                if (requiredWidth > availableWidth) {
                    // Move to next line
                    currentY += lineHeight + this.gap
                    currentX = x
                    lineHeight = 0
                }
            }

            // Layout the child
            this.layoutChild(child, currentX, currentY)

            // Update line height
            lineHeight = Math.max(lineHeight, childHeight)

            // Move to next position
            if (childWidth > 0) {
                currentX += childWidth + this.gap
            }
        }
    }
}

interface ResolvedOption {
    label: string
    value: string
}

export class ChoiceOption {
    /** Required: Display label for the option (dynamic) */
    label: DynamicString
    /** Required: Value identifier for the option (static string) */
    value: string

    constructor() {
        this.label = "label"
        this.value = "value"
    }
    constructor(label: DynamicString, value: string) {
        this.label = label
        this.value = value
    }

    /** Parse a single ChoiceOption from JSON element */
    static fromJSON(jsonElement: jsonx.JsonElement): ChoiceOption | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Extract required label field - must be DynamicString
        const labelElem = jsonElement.tryGetElement("label")
        if (labelElem === undefined) {
            return undefined
        }
        const label = DynamicParser.parseDynamicString(labelElem)
        if (label === undefined) {
            return undefined
        }

        // Extract required value field - must be string
        const valueElem = jsonElement.tryGetElement("value")
        if (valueElem === undefined || valueElem.jsonType !== jsonx.JsonType.JsonString) {
            return undefined
        }
        const value = valueElem.asString()

        return new ChoiceOption(label, value)
    }
}

export class ChoicePickerOptions extends CatalogComponentCommonOptions {
    /** Optional: Label for the group of options (dynamic) */
    label?: DynamicString
    /** Required: Array of available choices */
    options: ChoiceOption[]
    /** Required: Currently selected values (dynamic) */
    value: DynamicStringList
    /** Optional: Selection behavior variant */
    variant?: ChoicePickerVariant = ChoicePickerVariant.MutuallyExclusive
    /** Optional: Visual display style */
    displayStyle?: ChoicePickerDisplayStyle = ChoicePickerDisplayStyle.Checkbox
    /** Optional: Whether the picker can be filtered */
    filterable?: boolean = false

    constructor() {
        super()
        this.options = []
        this.value = []
    }
    constructor(id: string, options: ChoiceOption[], value: DynamicStringList) {
        super(id)
        this.options = options
        this.value = value
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): ChoicePickerOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        // Parse optional label field (DynamicString)
        let label: DynamicString | undefined = undefined
        const labelElem = jsonElement.tryGetElement("label")
        if (labelElem !== undefined) {
            label = DynamicParser.parseDynamicString(labelElem)
            // label can be undefined if invalid, but we ignore and keep undefined
        }

        // Extract required options field - must be array
        const optionsElem = jsonElement.tryGetElement("options")
        if (optionsElem === undefined || optionsElem.jsonType !== jsonx.JsonType.JsonArray) {
            return undefined
        }
        const optionsArray = optionsElem.asArray()
        const parsedOptions: ChoiceOption[] = []
        for (let i = 0; i < optionsArray.length; i++) {
            const optionElem = optionsArray[i]
            const choiceOption = ChoiceOption.fromJSON(optionElem)
            if (choiceOption === undefined) {
                // Invalid option, fail entire parsing
                return undefined
            }
            parsedOptions.push(choiceOption)
        }
        // At least one option required
        if (parsedOptions.length === 0) {
            return undefined
        }

        // The selected values, when they can be read.
        //
        // A picker with nothing selected is a perfectly good picker, so an
        // unreadable `value` costs the preselection rather than the component.
        // It used to cost the component: the parse refused it, `undefined` went
        // back to the renderer, and the picker was dropped from the surface
        // without a word — which is how a card's question cell went missing
        // entirely when the value slot was handed a number by mistake.
        const valueElem = jsonElement.tryGetElement("value")
        let value: DynamicStringList = []
        if (valueElem !== undefined) {
            const parsed = DynamicParser.parseDynamicStringList(valueElem)
            if (parsed !== undefined) {
                value = parsed
            } else {
                console.error(`[ChoicePicker] ignoring an unreadable value on ${commonOptions.id}`)
            }
        }

        const choiceOptions = new ChoicePickerOptions(commonOptions.id, parsedOptions, value)
        // Copy common properties
        choiceOptions.accessibility = commonOptions.accessibility
        choiceOptions.weight = commonOptions.weight
        choiceOptions.columnSpan = commonOptions.columnSpan
        choiceOptions.rowSpan = commonOptions.rowSpan
        if (label !== undefined) {
            choiceOptions.label = label
        }

        // Parse optional variant field
        const variantElem = jsonElement.tryGetElement("variant")
        if (variantElem !== undefined && variantElem.jsonType === jsonx.JsonType.JsonString) {
            choiceOptions.variant = parseChoicePickerVariant(variantElem.asString())
        }

        // Parse optional displayStyle field
        const displayStyleElem = jsonElement.tryGetElement("displayStyle")
        if (displayStyleElem !== undefined && displayStyleElem.jsonType === jsonx.JsonType.JsonString) {
            choiceOptions.displayStyle = parseChoicePickerDisplayStyle(displayStyleElem.asString())
        }

        // Parse optional filterable field
        const filterableElem = jsonElement.tryGetElement("filterable")
        if (filterableElem !== undefined) {
            if (filterableElem.jsonType === jsonx.JsonType.JsonTrue || filterableElem.jsonType === jsonx.JsonType.JsonFalse) {
                choiceOptions.filterable = filterableElem.asBoolean()
            }
        }

        // Extra fields are ignored as per A2UI schema
        return choiceOptions
    }
}

@memo
export function ChoicePicker(options: ChoicePickerOptions): void {
    UseA2UIStyle(options)
    const resolver = currentDynamicValueResolver()
    // Resolve label if present
    let groupLabel: string | undefined = undefined
    if (options.label !== undefined) {
        groupLabel = resolver.resolveDynamicString(options.label!)
    }
    // Resolve options labels dynamically
    const resolvedOptions: ResolvedOption[] = []
    for (const option of options.options) {
        const resolvedLabel = resolver.resolveDynamicString(option.label)
        if (resolvedLabel !== undefined) {
            resolvedOptions.push({ label: resolvedLabel, value: option.value })
        }
    }
    // Resolve initial selected values
    const resolvedInitialValues = resolver.resolveDynamicStringList(options.value)
    const initialValues: string[] = resolvedInitialValues !== undefined ? resolvedInitialValues : []
    const selectedValues: MutableState<string[]> = rememberMutableState<string[]>(initialValues)
    const displayStyle: ChoicePickerDisplayStyle = options.displayStyle ?? ChoicePickerDisplayStyle.Checkbox
    const variant: ChoicePickerVariant = options.variant ?? ChoicePickerVariant.MutuallyExclusive
    const isMultiple: boolean = variant === ChoicePickerVariant.MultipleSelection
    Component({}) {
        UseStyle({
            sizePolicy: SizePolicy.Wrapped
        })

        const updateSelection = (value: string, checked: boolean) => {
            let newSelection: string[]
            if (checked) {
                if (isMultiple) {
                    // Add to selection if not already present
                    if (!selectedValues.value.includes(value)) {
                        newSelection = [...selectedValues.value, value]
                    } else {
                        newSelection = selectedValues.value
                    }
                } else {
                    // Single selection: replace with this value only
                    newSelection = [value]
                }
            } else {
                // Remove from selection
                newSelection = selectedValues.value.filter(v => v !== value)
            }
            selectedValues.value = newSelection
            // Update the dynamic value
            resolver.updateDynamicStringList(options.value, newSelection)
        }

        switch (displayStyle) {
            case ChoicePickerDisplayStyle.Chips: {
                Column({
                    sizePolicy: SizePolicy.Wrapped,
                    contentGap: AmbientTheme().spacing.md
                }) {
                    if (groupLabel !== undefined) {
                        ArkText(groupLabel, {
                            padding: indents(2)
                        })
                    }
                    Container({
                        backgroundColor: Color.Transparent,
                        sizePolicy: SizePolicy.Wrapped
                    }) {
                        UseLayout(new ChipsLayout(8))
                        Repeat(resolvedOptions.length, (idx: int) => {
                            const option = resolvedOptions[idx]
                            const checked = () => selectedValues.value.includes(option.value)
                            Container({
                                sizePolicy: SizePolicy.Wrapped
                            }) {
                                OnClick(() => {
                                    updateSelection(option.value, !checked())
                                })
                                UseStyle(ThemeStyle("ChoicePicker"))
                                if (checked()) {
                                    UseStyle(ThemeStyle("ChoicePicker", 'Checked'))
                                }
                                ArkText(
                                    option.label, checked()
                                    ? ThemeStyle("ChoicePicker", "TextChecked") as TextStyle
                                    : ThemeStyle("ChoicePicker", "Text") as TextStyle
                                )
                            }
                        })
                    }
                }
                break;
            }
            case ChoicePickerDisplayStyle.Checkbox: {
                Column({
                    backgroundColor: Color.Transparent,
                    sizePolicy: SizePolicy.Wrapped
                }) {
                    if (groupLabel !== undefined) {
                        ArkText(groupLabel, {
                            padding: indents(2)
                        })
                    }
                    Repeat(resolvedOptions.length, (idx: int) => {
                        const option = resolvedOptions[idx]
                        const checked = () => selectedValues.value.includes(option.value)
                        // ArkCheckBox have internal logic that inherits standard themed style for CheckBox
                        ArkCheckBox(checked(), {
                            padding: indents(2),
                            text: option.label,
                            onClick: () => {
                                updateSelection(option.value, !checked())
                            }
                        })
                    })
                }
                break;
            }
        }
    }
}
