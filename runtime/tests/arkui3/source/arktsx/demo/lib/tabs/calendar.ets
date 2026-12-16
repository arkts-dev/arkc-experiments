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
    Button,
    Row,
    Column,
    Container,
    indents,
    Text,
    SizePolicy,
    Alignment,
    MonthView,
    SmallMonthView,
    DayView,
    CalendarSettings,
    CalendarInfo,
    tr,
    ComboBoxClock,
    rememberClockState,
    ClockState,
    DropdownStyle,
    ComboBoxStyle,
    TextStyle
} from 'arktsx.ui'

import {
    RunEffect,
    mutableState,
    remember,
    rememberMutableState,
    MutableState
} from 'arkui.incremental.runtime'
import { Title } from "../utils/headers"
import { Platform, PointerEvent } from "arktsx.graphics"

@memo
export function CalendarTab(): void {
    const currentDate = new Date()
    const settings: CalendarSettings = remember(() => new CalendarSettings())
    const info = remember(() => new CalendarInfo(currentDate))

    // RunEffect re-runs on locale change, but tr() doesn't create reactive
    // deps (root cause unknown). When it does, the mutableState guard prevents
    // addDayEvents from appending duplicate entries.
    const eventsSeeded = remember(() => mutableState(false))
    const dayName = tr("busy-day")
    const standupDesc = tr("daily-standup")
    const meetingDesc = tr("sprint-planning")
    const lunchDesc = tr("lunch")
    const designDesc = tr("design-review")
    const doctorDesc = tr("doctor-appointment")
    const meetingRoom = tr("room-3f")
    const doctorAddr = tr("clinic-address")
    RunEffect(dayName + standupDesc + meetingDesc + lunchDesc + designDesc + doctorDesc + meetingRoom + doctorAddr, () => {
        if (!eventsSeeded.value) {
            eventsSeeded.value = true
            info.addDayEvents(currentDate, {
                dayName: dayName,
                entries: [
                {
                    startTime: 10 * 60,         // 10:00
                    endTime: 10 * 60 + 30,      // 10:30
                    description: standupDesc,
                },
                {
                    startTime: 12 * 60,         // 12:00
                    endTime: 13 * 60,           // 13:00
                    description: meetingDesc,
                    optional: meetingRoom,
                },
                {
                    startTime: 13 * 60,         // 13:00
                    endTime: 14 * 60,           // 14:00
                    description: lunchDesc,
                },
                {
                    startTime: 15 * 60,         // 15:00
                    endTime: 15 * 60 + 45,      // 15:45
                    description: designDesc,
                },
                {
                    startTime: 19 * 60,         // 19:00
                    endTime: 20 * 60,           // 20:00
                    description: doctorDesc,
                    optional: doctorAddr,
                },
            ]
        })
        }
    })

    const dateText: MutableState<string> = rememberMutableState<string>(currentDate.toDateString())

    if (!Platform.isMobile()) {
        CalendarDemo(
            settings,
            info,
            dateText
        )
    } else {
        CalendarMobileDemo(
            settings,
            info,
            dateText
        )
    }
}

@memo
function CalendarDemo(
    settings: CalendarSettings,
    info: CalendarInfo,
    dateText: MutableState<string>
) {
    Column({ contentGap: 10, padding: indents(10) }) {
        Title("calendar")
        Row({
            contentGap: 10,
        }) {
            // Full-size calendar
            Container({
                alignment: Alignment.CenterTop,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
            }, () => {
                MonthView(settings, info, (newDate: Date) => {
                    dateText.value = newDate.toDateString()
                })
            })

            // Compact calendar (widget preview) — shares the same CalendarInfo
            Container({
                alignment: Alignment.CenterTop,
                width: 260,
                height: 400,
            }, () => {
                SmallMonthView(settings, info, (newDate: Date) => {
                    dateText.value = newDate.toDateString()
                })
            })

            // Schedule-style DayView — shows today's events
            Column({
                width: 300,
                height: 600,
                contentGap: 6
            }) {
                Container({
                    alignment: Alignment.CenterTop,
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                }, () => {
                    DayView(settings, info)
                })

                // Add-event buttons (shared with the mobile demo)
                AddEventButtons(info)
            }
        }
    }
}

// Shared "add event" buttons: appends a yoga event to today and
// team-sync + gym events to tomorrow. Used by both the desktop and
// mobile calendar demos, so it lives here rather than in either one.
@memo
function AddEventButtons(info: CalendarInfo): void {
    const todayName = tr("busy-day")
    const yogaDesc = tr("evening-yoga")
    const yogaPlace = tr("studio-7")
    const tomorrowName = tr("busy-tomorrow")
    const syncDesc = tr("team-sync")
    const gymDesc = tr("gym")

    const addToday = (_event: PointerEvent) => {
        info.addDayEvents(new Date(), {
            dayName: todayName,
            entries: [
                {
                    startTime: 18 * 60,         // 18:00
                    endTime: 19 * 60 + 30,      // 19:30
                    description: yogaDesc,
                    optional: yogaPlace,
                },
            ]
        })
    }

    const addTomorrow = (_event: PointerEvent) => {
        const tomorrow = new Date()
        tomorrow.setDate(tomorrow.getDate() + 1)
        info.addDayEvents(tomorrow, {
            dayName: tomorrowName,
            entries: [
                {
                    startTime: 9 * 60,          // 09:00
                    endTime: 10 * 60,           // 10:00
                    description: syncDesc,
                },
                {
                    startTime: 17 * 60,         // 17:00
                    endTime: 18 * 60,           // 18:00
                    description: gymDesc,
                },
            ]
        })
    }

    if (Platform.isMobile()) {
        // Phone: buttons side by side.
        Row({ contentGap: 6, heightPolicy: SizePolicy.Wrapped }) {
            Button({ onClick: addToday }, () => {
                Text(tr("add-today-event"))
            })
            Button({ onClick: addTomorrow }, () => {
                Text(tr("add-tomorrow-events"))
            })
        }
    } else {
        // Desktop: buttons stacked.
        Column({ contentGap: 6 }) {
            Button({ onClick: addToday }, () => {
                Text(tr("add-today-event"))
            })
            Button({ onClick: addTomorrow }, () => {
                Text(tr("add-tomorrow-events"))
            })
        }
    }
}

@memo
function CalendarMobileDemo(
    settings: CalendarSettings,
    info: CalendarInfo,
    dateText: MutableState<string>
): void {
    Column({ contentGap: 10, padding: indents(10) }) {
        Title("calendar")

        // Compact single calendar — fixed height so the schedule below fits.
        Container({
            alignment: Alignment.CenterTop,
            widthPolicy: SizePolicy.Stretched,
            height: 300,
        }, () => {
            SmallMonthView(settings, info, (newDate: Date) => {
                dateText.value = newDate.toDateString()
            })
        })

        const clockState: ClockState = rememberClockState(11, 34, 15)
        ComboBoxClock(clockState, {
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            textStyle: {
                fontSize: 14
            } as TextStyle,
            comboboxStyle: {
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                dropdownStyle: {
                    maxHeight: 100
                } as DropdownStyle
            } as ComboBoxStyle
        })

        // Add-event buttons (side by side on mobile).
        // AddEventButtons(info)

        // Today's schedule — fills the remaining vertical space.
        // Container({
        //     alignment: Alignment.CenterTop,
        //     widthPolicy: SizePolicy.Stretched,
        //     heightPolicy: SizePolicy.Stretched,
        // }, () => {
        //     DayView(settings, info)
        // })
    }
}

