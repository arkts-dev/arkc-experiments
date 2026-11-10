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
    Component,
    UseStyle,
    MonthView,
    CalendarSettings,
    CalendarInfo,
    ComboBoxClock,
    rememberClockState,
    ClockState,
    DropdownStyle,
    TextStyle,
    ComboBoxStyle,
    ThemeStyle,
    SizePolicy,
    Container,
    Alignment,
    indents,
    Column as ArkColumn,
    Text as ArkText,
    Color
} from "arktsx.ui"
import {
    CatalogComponentCommonOptions,
    UseA2UIStyle
} from "./types"
import {
    remember,
    rememberMutableState,
    MutableState,
    RunEffect
} from 'arkui.incremental.runtime'
import {
    currentDynamicValueResolver
} from "./state"

export class DateTimeInputOptions extends CatalogComponentCommonOptions {
    /** Required: Current date-time value (ISO 8601 string) */
    value: string
    /** Optional: Whether date input is enabled */
    enableDate?: boolean = true
    /** Optional: Whether time input is enabled */
    enableTime?: boolean = false
    /** Optional: Minimum allowed date-time (ISO 8601 string) */
    min?: string
    /** Optional: Maximum allowed date-time (ISO 8601 string) */
    max?: string
    /** Optional: Label for the date-time input */
    label?: string

    private curDate: Date

    constructor() {
        super()
        this.curDate = new Date(Date.now())
        this.value = this.curDate.toISOString()
    }
    constructor(id: string, value: string) {
        super(id)
        this.value = value
        this.curDate = new Date(value)
    }

    dateOutput(): string {
        return this.curDate.toString()
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): DateTimeInputOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        // Extract required value field - must be string
        const valueElem = jsonElement.tryGetElement("value")
        if (valueElem === undefined || valueElem.jsonType !== jsonx.JsonType.JsonString) {
            return undefined
        }
        const value = valueElem.asString()

        const options = new DateTimeInputOptions(commonOptions.id, value)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional enableDate field
        const enableDateElem = jsonElement.tryGetElement("enableDate")
        if (enableDateElem !== undefined) {
            if (enableDateElem.jsonType === jsonx.JsonType.JsonTrue || enableDateElem.jsonType === jsonx.JsonType.JsonFalse) {
                options.enableDate = enableDateElem.asBoolean()
            }
        }

        // Parse optional enableTime field
        const enableTimeElem = jsonElement.tryGetElement("enableTime")
        if (enableTimeElem !== undefined) {
            if (enableTimeElem.jsonType === jsonx.JsonType.JsonTrue || enableTimeElem.jsonType === jsonx.JsonType.JsonFalse) {
                options.enableTime = enableTimeElem.asBoolean()
            }
        }

        // Parse optional min field
        const minElem = jsonElement.tryGetElement("min")
        if (minElem !== undefined && minElem.jsonType === jsonx.JsonType.JsonString) {
            options.min = minElem.asString()
        }

        // Parse optional max field
        const maxElem = jsonElement.tryGetElement("max")
        if (maxElem !== undefined && maxElem.jsonType === jsonx.JsonType.JsonString) {
            options.max = maxElem.asString()
        }

        // Parse optional label field
        const labelElem = jsonElement.tryGetElement("label")
        if (labelElem !== undefined && labelElem.jsonType === jsonx.JsonType.JsonString) {
            options.label = labelElem.asString()
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

@memo
export function DateTimeInput(options: DateTimeInputOptions): void {
    const resolver = currentDynamicValueResolver()
    const dateStr: string = resolver.resolveDynamicString(options.value) ?? ""
    const selectedDate: MutableState<Date> = rememberMutableState<Date>(new Date(dateStr))
    const info = remember(() => new CalendarInfo(selectedDate.value))
    // Sync selectedDate and CalendarInfo when resolved dateStr changes
    RunEffect(dateStr, () => {
        const newDate = new Date(dateStr)
        selectedDate.value = newDate
        info.selectedDate = newDate
    })

    const settings = remember(() => new CalendarSettings())
    const height: number = 400
    ArkColumn({
        contentGap: 10,
        height: height
    }) {
        UseA2UIStyle(options)
        UseStyle(ThemeStyle("DateTimeInput"))

        MonthView(settings, info, (newDate: Date) => {
            selectedDate.value = newDate
        })

        // TODO: rememberClockState uses remember() internally, so hours/minutes/seconds
        // are initialized once and never update when RunEffect syncs selectedDate to a
        // new value from the server. The clock hands will show stale time until the user
        // manually changes them. Fix: add RunEffect keyed on dateStr to sync clockState
        // fields (hours/minutes/seconds) to the new date's values.
        const clockState: ClockState = rememberClockState(
            selectedDate.value.getHours(),
            selectedDate.value.getMinutes(),
            selectedDate.value.getSeconds()
        )
        ComboBoxClock(clockState, {
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            textStyle: {
                fontSize: 14
            } as TextStyle,
            comboboxStyle: {
                heightPolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
                dropdownStyle: {
                    maxHeight: 100
                } as DropdownStyle
            } as ComboBoxStyle
        })

        ArkText(`selected date: ${selectedDate.value.toDateString()}`)
        ArkText(`selected time:` + `${clockState.hours}:${clockState.minutes}:${clockState.seconds}`)
    }
}
