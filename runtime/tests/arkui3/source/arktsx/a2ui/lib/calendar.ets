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
    MonthView,
    CalendarSettings,
    CalendarInfo,
    DayEvents,
    CalendarEntry,
    fromKeyToDate,
    Column as ArkColumn
} from "arktsx.ui"
import {
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    DynamicNumber,
    UseA2UIStyle,
} from "./types"
import {
    remember,
} from 'arkui.incremental.runtime'
import { currentDynamicValueResolver } from "./state"

const WEEK_DAYS: string[] = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

function getDayName(date: Date): string {
    const dow: int = date.getDay()
    return WEEK_DAYS[dow === 0 ? 6 : dow - 1]
}

// TODO: Date objects are mutable — @memo compares by reference.
// If a Date is mutated externally, memo won't detect the change.
// Consider using a readonly wrapper or a timestamp number instead.
export interface ParsedEventDay {
    date: Date
    entries: CalendarEntry[]
}

export class CalendarOptions extends CatalogComponentCommonOptions {
    selectedDate?: DynamicString
    parsedEvents?: ParsedEventDay[]

    constructor() {
        super()
    }
    constructor(id: string) {
        super(id)
    }

    static fromJSON(jsonElement: jsonx.JsonElement): CalendarOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }
        const commonOptions: CatalogComponentCommonOptions | undefined =
            CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        const options: CalendarOptions = new CalendarOptions(commonOptions.id)
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        const selDateElem: jsonx.JsonElement | undefined = jsonElement.tryGetElement("selectedDate")
        if (selDateElem !== undefined) {
            const v: DynamicString | undefined = DynamicParser.parseDynamicString(selDateElem)
            if (v !== undefined) {
                options.selectedDate = v
            }
        }

        const eventsElem: jsonx.JsonElement | undefined = jsonElement.tryGetElement("events")
        if (eventsElem !== undefined && eventsElem.jsonType === jsonx.JsonType.JsonArray) {
            const eventsArray: jsonx.JsonElement[] = eventsElem.asArray()
            const parsed: ParsedEventDay[] = []

            for (let di: int = 0; di < eventsArray.length; di++) {
                const dayElement = eventsArray[di]
                if (dayElement.jsonType !== jsonx.JsonType.JsonObject) {
                    continue
                }

                const dateElem: jsonx.JsonElement | undefined = dayElement.tryGetElement("date")
                if (dateElem === undefined) {
                    continue
                }
                const dateVal: DynamicString | undefined = DynamicParser.parseDynamicString(dateElem)
                if (dateVal === undefined || typeof dateVal !== "string") {
                    continue
                }
                const date: Date | undefined = fromKeyToDate(dateVal as string)
                if (date === undefined) {
                    continue
                }

                const entriesElem: jsonx.JsonElement | undefined = dayElement.tryGetElement("entries")
                if (entriesElem === undefined || entriesElem.jsonType !== jsonx.JsonType.JsonArray) {
                    continue
                }
                const entriesArray: jsonx.JsonElement[] = entriesElem.asArray()
                const entries: CalendarEntry[] = []

                for (let ei = 0; ei < entriesArray.length; ei++) {
                    const entryElement = entriesArray[ei]
                    if (entryElement.jsonType !== jsonx.JsonType.JsonObject) {
                        continue
                    }

                    const stElem: jsonx.JsonElement | undefined = entryElement.tryGetElement("startTime")
                    const etElem: jsonx.JsonElement | undefined = entryElement.tryGetElement("endTime")
                    const descElem: jsonx.JsonElement | undefined = entryElement.tryGetElement("description")
                    const optElem: jsonx.JsonElement | undefined = entryElement.tryGetElement("optional")

                    if (stElem === undefined || etElem === undefined || descElem === undefined) {
                        continue
                    }

                    const stVal: DynamicNumber | undefined = DynamicParser.parseDynamicNumber(stElem)
                    const etVal: DynamicNumber | undefined = DynamicParser.parseDynamicNumber(etElem)
                    const descVal: DynamicString | undefined = DynamicParser.parseDynamicString(descElem)
                    if (stVal === undefined || etVal === undefined || descVal === undefined) {
                        continue
                    }

                    const optVal: DynamicString | undefined = optElem !== undefined ? DynamicParser.parseDynamicString(optElem) : undefined
                    const optional: string | undefined = (optVal !== undefined) ? optVal as string : undefined
                    entries.push({
                        startTime: (stVal as number).toInt(),
                        endTime: (etVal as number).toInt(),
                        description: descVal as string,
                        optional: optional,
                    } as CalendarEntry)
                }

                if (entries.length > 0) {
                    parsed.push({ date: date, entries: entries } as ParsedEventDay)
                }
            }

            if (parsed.length > 0) {
                options.parsedEvents = parsed
            }
        }

        return options
    }
}

@memo
export function Calendar(options: CalendarOptions): void {
    const resolver = currentDynamicValueResolver()

    const selectedDateStr: string | undefined = options.selectedDate !== undefined
        ? resolver.resolveDynamicString(options.selectedDate!)
        : undefined

    CalendarWidget(
        createCalendarData(selectedDateStr, options.parsedEvents),
        options
    )
}

/**
 * createCalendarData builds the CalendarInfo
 * from resolved input data.
 *
 * TODO: remember() caches CalendarInfo on first invocation and never re-populates
 * events on subsequent re-renders. If the server sends new parsedEvents, the
 * DayView will silently show stale event data. Fix: use RunEffect keyed on
 * a stable hash of events to sync CalendarInfo, or lift remember() to the
 * Calendar component and pass CalendarInfo as a parameter.
 */
@memo
function createCalendarData(
    selectedDateStr: string | undefined,
    events: ParsedEventDay[] | undefined
): CalendarInfo {
    // No smart casts on @memo params: copy them into plain locals so guards
    // narrow normally (linter and codegen agree).
    const selectedKey = selectedDateStr
    const eventDays = events
    const initialDate: Date = selectedKey !== undefined
        ? (fromKeyToDate(selectedKey) ?? new Date())
        : new Date()

    const info: CalendarInfo = remember<CalendarInfo>(() => {
        const inf: CalendarInfo = new CalendarInfo(initialDate)
        if (eventDays !== undefined) {
            for (const day of eventDays) {
                inf.addDayEvents(day.date, {
                    dayName: getDayName(day.date),
                    entries: day.entries,
                } as DayEvents)
            }
        }
        return inf
    })

    return info
}

/**
 * CalendarWidget renders the calendar UI with pre-built data.
 */
@memo
function CalendarWidget(
    info: CalendarInfo,
    options: CalendarOptions
): void {
    const settings: CalendarSettings = remember(() => {
        const s = new CalendarSettings(true, true)
        // MonthView/DayView are wrapped in AnimatedVisibility whose entrance animation
        // (duration = animationDuration) leaves the grid mid-transition (offset/transition
        // < 1) in a static render, so it renders blank. duration 0 snaps it to fully shown.
        s.animationDuration = 0
        return s
    })
    // ArkColumn (a flow layout) — not Container — so MonthView's AnimatedVisibility gets
    // measured and its OnResize fires (AnimatedVisibility sizes content from remembered
    // width/height that only update via OnResize). Container doesn't drive that, so the
    // grid stays at 0. Same wrapper DateTimeInput uses (ArkColumn height: 300).
    ArkColumn({
        height: 360,
    }) {
        UseA2UIStyle(options)
        MonthView(settings, info)
    }
}
