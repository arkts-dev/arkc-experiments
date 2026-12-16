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
    mutableState,
    MutableState,
} from 'arkui.incremental.runtime'

export const WEEK_DAYS: string[] = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
export const CALENDAR_MONTHS: string[] = ["January", "February", "March", "April", "May", "June", "July",
    "August", "September", "October", "November", "December"]

/**
 * Class controlling which view ({@link MonthView} or {@link DayView}) will be shown or hidden.
 */
export class CalendarSettings {
    /**
     * State which is responsible for visibility of {@link DayView} .
     */
    isDayViewVisible: MutableState<boolean>
    /**
     * State which is responsible for visibility of {@link MonthView} .
     */
    isMonthViewVisible: MutableState<boolean>
    /**
     * State which is responsible for switching animation's direction during navigation between the views.
     */
    isBackwardAnimation: MutableState<boolean> = mutableState(false)
    /**
     * The animation time in milliseconds for navigation between the views.
     */
    animationDuration?: int

    constructor(
        dayViewVisibility?: boolean,
        monthViewVisibility?: boolean,
        yearViewVisibility?: boolean
    ) {
        this.isDayViewVisible = mutableState(dayViewVisibility === undefined ? true : dayViewVisibility)
        this.isMonthViewVisible = mutableState(monthViewVisibility === undefined ? true : monthViewVisibility)
    }
}

export interface CalendarEntry {
    startTime: int; // minutes
    endTime: int; // minutes
    description: string;
    // @SuppressWarnings("optional-interface-property")
    optional?: string;
}

export interface DayEvents {
    dayName: string;
    entries: CalendarEntry[];
}

/**
 * Class storing the information about current and selected dates.
 */
export class CalendarInfo {
    private _selectedDate: MutableState<Date> = mutableState(new Date())
    /**
     * Selected (clicked) date. Getter reads mutable state inline so every access subscribes to changes.
     */
    get selectedDate(): Date {
        return this._selectedDate.value
    }
    set selectedDate(d: Date) {
        this._selectedDate.value = d
    }
    /**
     * State which stores the current (real) date.
     */
    currentDate: MutableState<Date> = mutableState(new Date())
    /**
     * Map which contains day events in the format:
     * Key is date in "YYYY-MM-DD" format (see {@link toDateKey}). Value is a DayEvents object.
     */
    protected dayEvents: Map<string, DayEvents>
    /**
     * Bumped on date/event changes so state-readers (e.g. getDayEvents) notify subscribers.
     * Public so Repeat items and @memo bodies can read .value directly
     * (koala-ui pattern: direct MutableState access without function-call indirection).
     *
     * @see getDayEvents
     * @see selectDate
     */
    eventsVersion: MutableState<int> = mutableState(0)

    /**
     * Creates a calendar information class.
     *
     * @param providedDate - optional parameter to set initial date in {@link CalendarInfo}.
     * If this parameter is undefined, current date will be set as initial.
     * @param dayEvents - optional parameter, which can describe day events to be shown in {@link DayView}.
     * If this parameter is undefined, {@link DayView} won't show any event.
     */
    constructor(
        providedDate?: Date,
        dayEvents?: Map<string, DayEvents>
    ) {
        const eventsMap = new Map<string, DayEvents>()
        if (dayEvents !== undefined) {
            dayEvents.forEach((value: DayEvents, key: string) => {
                eventsMap.set(key, value)
            })
        }
        this.dayEvents = eventsMap

        const now = new Date()
        this.currentDate.value = now
        this.selectedDate = (providedDate === undefined) ? now : providedDate
    }

    /**
     * Sets the selected date from individual components.
     * Bumps {@link eventsVersion} so subscribers (e.g. DayView) re-render.
     */
    selectDate(day: int, month: int, year: int): void {
        this.selectedDate = new Date(year, month, day)
        this.eventsVersion.value++
    }

    /**
     * Sets the current (displayed) date from individual components.
     */
    setCurrentDate(day: int, month: int, year: int): void {
        this.currentDate.value = new Date(year, month, day)
    }

    /**
     * The calendar will show the set date.
     */
    jumpToDate(date: Date): void {
        this.selectedDate = date
    }

    /**
     * Replace all events for a date.
     */
    setDayEvents(day: Date, events: DayEvents): void {
        this.dayEvents.set(toDateKey(day), events)
        this.eventsVersion.value++
    }

    /**
     * Append events to an existing day. If the day has no events yet,
     * behaves like {@link setDayEvents}.
     */
    addDayEvents(day: Date, events: DayEvents): void {
        const key = toDateKey(day)
        const existing: DayEvents | undefined = this.dayEvents.get(key)
        if (existing !== undefined) {
            const merged: CalendarEntry[] = []
            for (let i = 0; i < existing.entries.length; i++) {
                // @SuppressWarnings("redundant-non-null-assertion")
                merged.push(existing.entries.at(i)!)
            }
            for (let i = 0; i < events.entries.length; i++) {
                // @SuppressWarnings("redundant-non-null-assertion")
                merged.push(events.entries.at(i)!)
            }
            this.dayEvents.set(key, {
                dayName: events.dayName,
                entries: merged
            })
        } else {
            this.dayEvents.set(key, events)
        }
        this.eventsVersion.value++
    }

    /**
     * Get events for a date. Reads {@link eventsVersion} state so callers
     * in a memo context re-render when events or selected date change.
     */
    getDayEvents(day: Date): DayEvents | undefined {
        this.eventsVersion.value  // subscribe to version changes
        return this.dayEvents.get(toDateKey(day))
    }
}

/**
 * Converts a Date to a "YYYY-MM-DD" key string using local date components.
 * Unlike toISOString(), this is unaffected by UTC offset and always
 * produces a key that matches the user's local date.
 */
export function toDateKey(date: Date): string {
    const y = date.getFullYear()
    const m = (date.getMonth() + 1).toString().padStart(2, "0")
    const d = date.getDate().toString().padStart(2, "0")
    return `${y}-${m}-${d}`
}

export function fromKeyToDate(keyStr: string): Date | undefined {
    const parts: string[] = keyStr.split('-')
    if (parts.length !== 3) {
        return undefined
    }
    const yNum: number = parseInt(parts[0])
    const mNum: number = parseInt(parts[1])
    const dNum: number = parseInt(parts[2])
    if (isNaN(yNum) || isNaN(mNum) || isNaN(dNum)) {
        return undefined
    }
    return new Date(yNum.toInt(), mNum.toInt() - 1, dNum.toInt())
}
