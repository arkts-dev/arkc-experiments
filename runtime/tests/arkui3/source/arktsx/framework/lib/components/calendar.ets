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
    PointerEvent
} from "arktsx.graphics"
import {
    Repeat,
    mutableState,
    remember,
    scheduleCallback,
} from 'arkui.incremental.runtime'
import { AnimatedVisibility } from "./animated/visibility"
import { Divider } from "./divider"
import {
    OnClick,
    rememberHoveredState,
    UseStyle,
    Component,
    UseComponentInfo,
} from "./component"
import { Style } from "./style"
import {
    Color,
} from "../graphics"
import {
    Alignment,
    Container,
    Column,
    Row,
    SizePolicy,
    Scrollable,
    ScrollableColumn,
    Orientation,
    withOrientation,
    Grid,
    GridDirection,
    indents,
    rememberScrollAdapter,
} from "../layout"
import {
    Spacer
} from "./spacer"
import {
    AmbientTheme,
    Shapes,
    ThemeStyle
} from "../theme"
import {
    Text,
    TextOverflow,
    TextStyle
} from "./text"
import {
    ImageByPathSVG
} from "./image"
import {
    SvgIcons
} from "./icons"
import {
    CalendarEntry,
    CalendarInfo,
    CalendarSettings,
    DayEvents,
    WEEK_DAYS,
    CALENDAR_MONTHS,
} from "./calendarCore"

// Layout constants used by calendar UI components
const daysInWeek: int = 7
const monthsInYear: int = 12
const dayHeaderHeight: int = 40
const maxCalendarWidth: int = 480
const monthSpacing: int = 5
const dayHeaderFontSize: int = 16
const hoursInDay: int = 24
const defaultScheduleHour: int = 9

/**
 * Calendar size variant passed to MonthView/MonthEntry.
 * Drives theme key ("Calendar" vs "SmallCalendar") and spacing.
 */
export enum CalendarTheme {
    Full = "Calendar",
    Compact = "SmallCalendar"
}

function getMondayIndex(date: Date): int {
    const dow: int = date.getDay()
    return (dow === 0) ? 6 : dow - 1
}

/**
 * Full-size month view showing a scrollable column of all 12 months.
 * Each month renders a 7-column grid of day cells via {@link MonthEntry}.
 * Clicking a day updates {@link info.selectedDate} and fires {@link onDateClicked}.
 *
 * @param settings - visibility and animation controls
 * @param info - calendar data (current date, selected date, events)
 * @param onDateClicked - called when a day is clicked, with the new selected date
 */
@memo
export function MonthView(
    settings: CalendarSettings,
    info: CalendarInfo,
    onDateClicked?: (date: Date) => void,
): void {
    AnimatedVisibility(settings.isMonthViewVisible.value, {
        color: Color.Transparent,
        onShow: {
            slide: settings.isBackwardAnimation.value
                ? Alignment.StartCenter
                : Alignment.EndCenter
        },
        duration: settings.animationDuration
    }) {
        Column({
            maxWidth: maxCalendarWidth,
        }) {
            UseStyle(ThemeStyle("Calendar", "CalendarCard"))
            // Week day headers: M  T  W  T  F  S  S
            Row({
                backgroundColor: Color.Transparent,
                height: dayHeaderHeight,
                contentGapStretched: true,
                contentAlignment: Alignment.Center
            }) {
                Repeat(
                    WEEK_DAYS.length,
                    (day: int) => {
                        Container({
                            backgroundColor: Color.Transparent
                        }) {
                            const weekDayStyle: TextStyle = ThemeStyle("Calendar", "WeekDayText") as TextStyle
                            Text(WEEK_DAYS[day][0], {
                                fontSize: weekDayStyle.fontSize,
                                fontStyle: weekDayStyle.fontStyle,
                                oneline: weekDayStyle.oneline,
                                color: weekDayStyle.color,
                                sizePolicy: SizePolicy.Stretched
                            })
                        }
                    }
                )
            }

            // Column of all months of the selected year — scroll to current month
            const currentMonth: int = info.currentDate.value.getMonth()
            const initialOffset: float = currentMonth.toFloat() / (monthsInYear - 1).toFloat()
            ScrollableColumn({
                contentGap: monthSpacing,
                initialOffset: initialOffset,
            }) {
                Repeat(monthsInYear, (index: int) => {
                    Container({
                        backgroundColor: Color.Transparent
                    }) {
                        UseStyle({
                            widthPolicy: SizePolicy.Stretched,
                            heightPolicy: SizePolicy.Wrapped,
                        })
                        const style: Style | undefined = AmbientTheme().styles.get("Calendar")
                        MonthEntry(info, index, style, onDateClicked, /* addDivider */ index < monthsInYear - 1)
                    }
                })
            }
        }
    }
}

function checked(date: Date, monthIdx: int, day: int): boolean {
    return (date.getMonth() === monthIdx) && (date.getDate() === day)
}

@memo
function MonthEntry(
    info: CalendarInfo,
    monthIdx: int,
    style: Style = {},
    onDateClicked?: (date: Date) => void,
    addDivider: boolean = false,
    variant: CalendarTheme = CalendarTheme.Full
) {
    const key: string = variant
    Column({
        color: Color.Transparent,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        // Month name (e.g. "February") — large bold, blue accent for current month
        const isCurrentMonth: boolean = info.selectedDate.getFullYear() === info.currentDate.value.getFullYear()
            && monthIdx === info.currentDate.value.getMonth()
        const monthTitleTheme: TextStyle = (isCurrentMonth
            ? ThemeStyle(key, "MonthTitleCurrent")
            : ThemeStyle(key, "MonthTitleText")
        ) as TextStyle
        Text(CALENDAR_MONTHS[monthIdx], {
            fontSize: monthTitleTheme.fontSize,
            fontStyle: monthTitleTheme.fontStyle,
            oneline: monthTitleTheme.oneline,
            color: monthTitleTheme.color,
            textOverflow: TextOverflow.Overflow,
        })
        const spacerHeight: float = variant === CalendarTheme.Compact ? 4.0f : 10.0f
        Spacer(0, spacerHeight)

        const year: int = info.selectedDate.getFullYear()
        const firstDayOfTheMonth: Date = new Date(year, monthIdx, 1)
        const firstDayOfTheWeek: int = getMondayIndex(firstDayOfTheMonth)
        const lastDayOfTheMonth: Date = new Date(year, monthIdx + 1, 0)
        const daysInMonth: int = lastDayOfTheMonth.getDate()
        // Days from previous month spilling into the first week
        const daysInPrevMonth: int = new Date(year, monthIdx, 0).getDate()
        let rows = 5
        if (daysInMonth + firstDayOfTheWeek > daysInWeek * 5) {
            rows = 6
        }

        Grid({
            columns: daysInWeek,
            rows: rows,
            direction: GridDirection.Row
        }) {
            Repeat(daysInMonth + firstDayOfTheWeek, (index: int) => {
                const day: int = index - firstDayOfTheWeek + 1
                Container(ThemeStyle(key, "Day")) {
                    const hovered = rememberHoveredState()
                    if (index < firstDayOfTheWeek) {
                        // Previous month day — faded gray, no interaction
                        const prevDay: int = daysInPrevMonth - firstDayOfTheWeek + index + 1
                        Text(`${prevDay}`, ThemeStyle(key, "DayTextOtherMonth") as TextStyle)
                    } else {
                        // Today: filled blue circle + white text
                        const isToday: boolean = info.currentDate.value.getFullYear() === year
                            && checked(info.currentDate.value, monthIdx, day)
                        // Weekend: Saturday (5) or Sunday (6) in Monday-first convention
                        const dayColumn: int = (firstDayOfTheWeek + day - 1) % 7
                        const isWeekend: boolean = dayColumn === 5 || dayColumn === 6
                        if (isToday) {
                            UseStyle(ThemeStyle(key, "CurrentDay"))
                        }
                        // Day number — priority: today > weekend > normal
                        const dayStyle: TextStyle = isToday
                            ? (ThemeStyle(key, "DayTextCurrent") as TextStyle)
                            : isWeekend
                            ? (ThemeStyle(key, "DayTextWeekend") as TextStyle)
                            : (ThemeStyle(key, "PrimaryText") as TextStyle)
                        Column({
                            color: Color.Transparent,
                            contentAlignment: Alignment.Center,
                            sizePolicy: SizePolicy.Wrapped,
                        }) {
                            Text(`${day}`, dayStyle)
                            // Event dot — lighter on today's filled circle
                            const dateKey: Date = new Date(year, monthIdx, day)
                            const events: DayEvents | undefined = info.getDayEvents(dateKey)
                            if (events !== undefined && events.entries.length > 0) {
                                Dot(ThemeStyle(key, isToday ? "EventDotCurrent" : "EventDot"))
                            }
                        }
                        // Hover: light gray overlay (skip today — keep blue fill visible)
                        if (hovered.value && !isToday) {
                            UseStyle(ThemeStyle(key, "Hovered"))
                        }
                        // Selected: blue stroke outline (preserves underlying bg)
                        if (checked(info.selectedDate, monthIdx, day)) {
                            UseStyle(ThemeStyle(key, "Selected"))
                        }
                        OnClick((event: PointerEvent) => {
                            info.selectDate(day, monthIdx, year)
                            if (onDateClicked !== undefined) {
                                // @SuppressWarnings("redundant-non-null-assertion")
                                onDateClicked!(info.selectedDate)
                            }
                        })
                    }
                }
            })
        }
        // Divider line below the month grid
        if (addDivider) {
            const dividerSpacing: float = variant === CalendarTheme.Compact ? 6.0f : 10.0f
            Spacer(0, dividerSpacing)
            Divider({ backgroundColor: ThemeStyle(key, "Divider").backgroundColor })
        }
    }
}

// ---- Compact calendar for widgets / small screens ----

const smallDayHeaderHeight: int = 24
const smallMonthSpacing: int = 2

/**
 * Compact month-view calendar for widgets and small screens.
 * Uses the "SmallCalendar" theme (smaller cells, smaller fonts, tighter spacing).
 *
 * @param settings - instance of {@link CalendarSettings} to control the views visibilities.
 * @param info - instance of {@link CalendarInfo} to get information about current and selected dates.
 * @param onDateClicked - listener of day clicked.
 */
@memo
export function SmallMonthView(
    settings: CalendarSettings,
    info: CalendarInfo,
    onDateClicked?: (date: Date) => void,
): void {
    AnimatedVisibility(settings.isMonthViewVisible.value, {
        color: Color.Transparent,
        onShow: {
            slide: settings.isBackwardAnimation.value
                ? Alignment.StartCenter
                : Alignment.EndCenter
        },
        duration: settings.animationDuration
    }) {
        Column({}) {
            UseStyle(ThemeStyle("SmallCalendar", "CalendarCard"))
            // Week day headers — compact
            Row({
                backgroundColor: Color.Transparent,
                height: smallDayHeaderHeight,
                contentGapStretched: true,
                contentAlignment: Alignment.Center
            }) {
                Repeat(
                    WEEK_DAYS.length,
                    (day: int) => {
                        Container({
                            backgroundColor: Color.Transparent
                        }) {
                            const weekDayStyle: TextStyle = ThemeStyle("SmallCalendar", "WeekDayText") as TextStyle
                            Text(WEEK_DAYS[day][0], {
                                fontSize: weekDayStyle.fontSize,
                                fontStyle: weekDayStyle.fontStyle,
                                oneline: weekDayStyle.oneline,
                                color: weekDayStyle.color,
                                sizePolicy: SizePolicy.Stretched
                            })
                        }
                    }
                )
            }

            const currentMonth: int = info.currentDate.value.getMonth()
            const initialOffset: float = currentMonth.toFloat() / (monthsInYear - 1).toFloat()
            ScrollableColumn({
                contentGap: smallMonthSpacing,
                initialOffset: initialOffset,
            }) {
                Repeat(monthsInYear, (index: int) => {
                    Container({
                        backgroundColor: Color.Transparent
                    }) {
                        UseStyle({
                            widthPolicy: SizePolicy.Stretched,
                            heightPolicy: SizePolicy.Wrapped,
                        })
                        MonthEntry(info, index, undefined, onDateClicked, /* addDivider */ index < monthsInYear - 1, CalendarTheme.Compact)
                    }
                })
            }

            // TODO: use lazy rendering. The calendar eagerly composes all 12 months
            // (Repeat below), which is slow enough that the tab-switch transition
            // animation gets stuck mid-flight — the incoming tab stays translated
            // off-screen (see demo/lib/main.ets TabController `duration: 1000`).
            // Lazy semantics (LazyScrollableList + Items) fix the transition, but are
            // still raw/buggy. Once they're stable: replace the ScrollableColumn below
            // with this block AND re-enable the calendar tab in demo/lib/main.ets.
            // LazyScrollableList({
            //     lazy: {
            //         adapter: adapter,
            //         capacity: 2,
            //         capacityUnits: CapacityUnits.Pages,
            //     },
            //     orientation: Orientation.Vertical,
            //     contentGap: smallMonthSpacing,
            // } as LazyScrollableListStyle) {
            //     Items(monthsInYear.toLong(), (index: long) => {
        }
    }
}

/**
 * Schedule-style day view showing 24 hour slots with events at matching hours.
 * Each slot reads state via {@link getEventAtHour} so Repeat items re-render
 * when the selected date or events change (see {@link CalendarInfo#version}).
 *
 * @param settings - visibility control
 * @param info - calendar data (selected date + events)
 */
@memo
export function DayView(
    settings: CalendarSettings,
    info: CalendarInfo,
): void {
    AnimatedVisibility(settings.isDayViewVisible.value, {
        color: Color.Transparent,
        onShow: { slide: Alignment.EndCenter },
        duration: settings.animationDuration,
        heightPolicy: SizePolicy.Stretched
    }) {
        Column({}) {
            UseStyle(ThemeStyle("Calendar", "Schedule"))

            // Header: "Wednesday 29"
            Container({
                padding: indents(16, 20, 8, 20),
                color: Color.Transparent,
                heightPolicy: SizePolicy.Wrapped,
            }) {
                const dayOfTheWeek: int = getMondayIndex(info.selectedDate)
                Text(WEEK_DAYS[dayOfTheWeek] + " " + info.selectedDate.getDate().toString(),
                    ThemeStyle("Calendar", "ScheduleHeader") as TextStyle)
            }

            const scrollAdapter = rememberScrollAdapter()
            // Scroll to first event after layout. scheduleCallback runs once
            // (mutableState guard prevents re-trigger on recomposition).
            // TODO: replace with scrollAdapter.scrollToIndex() once available.
            const initialScrollDone = remember(() => mutableState(false))
            if (!initialScrollDone.value) {
                scheduleCallback(() => {
                    const firstEventHour: float = findFirstEventHour(info)
                    const slotHeight: float = scrollAdapter.contentSize / hoursInDay.toFloat()
                    if (slotHeight > 0) {
                        scrollAdapter.scrollTo(firstEventHour * slotHeight, /* duration */ 0)
                    }
                    initialScrollDone.value = true
                })
            }

            // Hour slots with events at matching hours
            Scrollable(scrollAdapter, withOrientation(Orientation.Vertical, { contentGap: 4 })) {
                Repeat(hoursInDay, (hour: int) => {
                    Container({}) {
                        UseStyle(ThemeStyle("Calendar", "TimeSlot"))
                        Row({
                            contentGap: 12,
                            color: Color.Transparent,
                            widthPolicy: SizePolicy.Stretched,
                        }) {
                            // Time label: "09:00"
                            Text(formatHHMM(hour * 60),
                                ThemeStyle("Calendar", "TimeSlotLabel") as TextStyle)

                            // Timeline SVG point
                            ImageByPathSVG(SvgIcons.VerticalTimelinePoint, {
                                foreground: AmbientTheme().colors.special.warning,
                                width: 16,
                                height: 16
                            })

                            // getEventAtHour → getDayEvents reads eventsVersion.value,
                            // creating a per-item reactive subscription.
                            const entry: CalendarEntry | undefined = getEventAtHour(info, hour)
                            if (entry !== undefined) {
                                Column({
                                    contentGap: 2,
                                    color: Color.Transparent,
                                    widthPolicy: SizePolicy.Stretched,
                                }) {
                                    Text(entry.description,
                                        ThemeStyle("Calendar", "PrimaryText") as TextStyle)
                                    if (entry.optional !== undefined) {
                                        Text(entry.optional!,
                                            ThemeStyle("Calendar", "TertiaryText") as TextStyle)
                                    }
                                }
                            }
                        }
                    }
                })
            }
        }
    }
}

@memo
function Dot(style: Style): void {
    Component({
        hoverable: false,
        focusable: false,
        corners: Shapes.toBorder(AmbientTheme().shapes.circular),
    }) {
        UseStyle(style)
        UseComponentInfo({ name: 'Dot' })
    }
}

function formatHHMM(minutes: int): string {
    const hh: string = Math.floor(minutes / 60).toString().padStart(2, "0")
    const mm: string = (minutes % 60).toString().padStart(2, "0")
    return `${hh}:${mm}`
}

function findFirstEventHour(info: CalendarInfo): float {
    const dayEvents: DayEvents | undefined = info.getDayEvents(info.selectedDate)
    if (dayEvents === undefined || dayEvents.entries.length === 0) {
        return Int.toFloat(defaultScheduleHour)
    }
    let earliest = 24
    for (let i = 0; i < dayEvents.entries.length; i++) {
        // @SuppressWarnings("redundant-non-null-assertion")
        const h: int = Double.toInt(Math.floor(dayEvents.entries.at(i)!.startTime / 60))
        if (h < earliest) {
            earliest = h
        }
    }
    return Int.toFloat(earliest)
}

/**
 * Looks up the event at a given hour for the currently selected date.
 * Reads eventsVersion via getDayEvents, creating a reactive subscription
 * in the caller's @memo scope.
 */
function getEventAtHour(info: CalendarInfo, hour: int): CalendarEntry | undefined {
    const dayEvents: DayEvents | undefined = info.getDayEvents(info.selectedDate)
    if (dayEvents === undefined) {
        return undefined
    }
    for (let i = 0; i < dayEvents.entries.length; i++) {
        // @SuppressWarnings("redundant-non-null-assertion")
        const entry: CalendarEntry = dayEvents.entries.at(i)!
        if (Double.toInt(Math.floor(entry.startTime / 60)) === hour) {
            return entry
        }
    }
    return undefined
}
