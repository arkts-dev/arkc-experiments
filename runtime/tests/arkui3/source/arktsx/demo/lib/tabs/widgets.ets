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
import {
    Button,
    ButtonViewType,
    Row,
    ScrollableColumn,
    Text,
    Column,
    Container,
    Color,
    indents,
    Alignment,
    SizePolicy,
    IconByPathSVG,
    Divider,
    DividerAxis,
    // --- SVG icons ---
    SvgIcons,
    RadialGradient,
    RoundedCorners,
    UseStyle,
    // --- Widget layout primitives (from framework) ---
    WidgetShell,
    WidgetContent,
    Row1,
    Row2,
    Row3,
    TitleRow,
    FooterRow,
    // --- Gauge primitives ---
    CircularGauge,
    CircularGaugeCenter,
    // --- Utility primitives ---
    IconLabel,
    HeroMetric,
    TimelineEvent,
    IconTile,
    RoundIconButton,
    InfoAndIcon,
    LabeledRow,
    LabeledRowItem,
    ListStack,
    HeaderPlusGauge,
    widgetGradient,
    // --- Constants ---
    FONT_HERO,
    FONT_BODY,
    ICON_HERO,
    // --- Base components ---
    Grid,
    GridItem,
    CircularProgress,
    ProgressBar,
    WidgetStyle,
    withWidgetTheme,
    tr,
} from "arktsx.ui"
import {
    Repeat,
} from "arkui.incremental.runtime"
import { FontStyle } from "arktsx.graphics"
import { Title, Caption, Title3 } from "../utils/headers"

// ============================================================================
// Shared gradient presets
// ============================================================================

const widgetBlueGradient: RadialGradient = widgetGradient([
    Color.create(0x3677E6),
    Color.create(0x052BAE)
])

const widgetGreenGradient: RadialGradient = widgetGradient([
    Color.create(0x4CAF50),
    Color.create(0x2E7D32)
])

const widgetDeepBlueGradient: RadialGradient = widgetGradient([
    Color.create(0x3377F0),
    Color.create(0x1A4DB8)
])

const widgetPurpleGradient: RadialGradient = widgetGradient([
    Color.create(0x7E57C2),
    Color.create(0x4527A0)
])

const widgetDarkGradient: RadialGradient = widgetGradient([
    Color.create(0x3A2040),
    Color.create(0x1A1020)
])

// ============================================================================
// Row helpers — reduce boilerplate for template/widget demo rows
// ============================================================================

@memo
function WidgetRow(
    label1: string, widget1: () => void,
    label2: string, widget2: () => void
): void {
    Row({ contentGap: 10, color: Color.Transparent, padding: indents(8), sizePolicy: SizePolicy.Wrapped }) {
        Column({ sizePolicy: SizePolicy.Wrapped }) {
            Title3(label1)
            widget1()
        }
        Column({ sizePolicy: SizePolicy.Wrapped }) {
            Title3(label2)
            widget2()
        }
    }
}

@memo
function TemplateCell(
    title: string,
    desc: string,
    shellStyle: WidgetStyle,
    content: () => void
): void {
    Column({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentGap: 4 }) {
        Title3(title)
        Caption(desc)
        WidgetShell(shellStyle) {
            WidgetContent(undefined) { content() }
        }
    }
}

@memo
function TemplateRow(
    title1: string,
    desc1: string,
    style1: WidgetStyle,
    content1: () => void,
    title2: string,
    desc2: string,
    style2: WidgetStyle,
    content2: () => void
): void {
    Row({ contentGap: 10, color: Color.Transparent, padding: indents(8), sizePolicy: SizePolicy.Wrapped }) {
        TemplateCell(title1, desc1, style1) { content1() }
        TemplateCell(title2, desc2, style2) { content2() }
    }
}

// ============================================================================
// Tab entry point
// ============================================================================

@memo
export function TabWidgets(): void {
    withWidgetTheme() {
    ScrollableColumn({ sizePolicy: SizePolicy.Stretched }) {
        Title("widget-templates-title")

        TemplateRow(
            "template-icon-label", "template-icon-label-desc", { gradient: widgetBlueGradient },
                () => {
                    IconLabel(SvgIcons.Alarm, 14, tr("set-reminder"), Color.create(0xF7CE00), Color.White, { fontSize: 12, fontStyle: FontStyle.BOLD })
                    IconLabel(SvgIcons.Check, 12, tr("task-complete"), Color.create(0x4CAF50), Color.create(0xCCFFFFFF), { fontSize: 11 })
                },
            "template-hero-metric", "template-hero-metric-desc", { gradient: widgetGreenGradient },
                () => { HeroMetric("72", tr("bpm"), { valueFontSize: 40, labelFontSize: 12 }) }
        )

        TemplateRow(
            "template-icon-tile", "template-icon-tile-desc", { gradient: widgetPurpleGradient },
                () => { IconTile(SvgIcons.MusicNotes, 22, tr("daily-mix"), Color.White, Color.create(0xCCFFFFFF), { fontSize: 11, fontStyle: FontStyle.BOLD }) },
            "template-round-icon-button", "template-round-icon-button-desc", { gradient: widgetDeepBlueGradient },
                () => {
                    Row({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Stretched,
                        color: Color.Transparent,
                        contentAlignment: Alignment.Center,
                    }) {
                        RoundIconButton(44, 22, SvgIcons.Heart, Color.create(0xE53935), Color.White, () => {})
                    }
                }
        )

        TemplateRow(
            "template-info-and-icon", "template-info-and-icon-desc", { gradient: widgetBlueGradient },
                () => { InfoAndIcon("31°", SvgIcons.Sun, { valueFontSize: 40, iconSize: 36, iconColor: Color.create(0xF7CE00) }) },
            "template-timeline-event", "template-timeline-event-desc", { gradient: widgetDarkGradient },
                () => {
                    TimelineEvent("14:00", tr("design-review"), {
                        color: Color.create(0xF7CE00),
                        titleFontSize: 14,
                        timeFontSize: 11,
                    })
                }
        )

        TemplateRow(
            "template-labeled-row", "template-labeled-row-desc", { backgroundColor: Color.create(0x2A2040) },
                () => {
                    LabeledRow({
                        icon: SvgIcons.Check,
                        iconColor: Color.create(0x4CAF50),
                        label: tr("sprint-planning"),
                        trailing: "10:00 AM",
                    })
                },
            "template-list-stack", "template-list-stack-desc", { backgroundColor: Color.create(0x2A2040) },
                () => {
                    const items: LabeledRowItem[] = [
                        { icon: SvgIcons.Check, iconColor: Color.create(0x4CAF50), label: tr("standup"), trailing: "9:00" },
                        { icon: SvgIcons.Bell, iconColor: Color.create(0xF7CE00), label: tr("review-meeting"), trailing: "11:00" },
                        { icon: SvgIcons.Calendar, iconColor: Color.create(0x64B5F6), label: tr("lunch"), trailing: "12:30" },
                    ]
                    ListStack(items, 4)
                }
        )

        Row({ contentGap: 10, color: Color.Transparent, padding: indents(8), sizePolicy: SizePolicy.Wrapped }) {
            TemplateCell("template-header-plus-gauge", "template-header-plus-gauge-desc", { gradient: widgetGreenGradient }) {
                HeaderPlusGauge(tr("activity"), () => {
                    CircularProgress(72, {
                        indicatorSize: 52,
                        strokeWidth: 6,
                        trackColor: Color.create(0x44FFFFFF),
                        progressColor: Color.White,
                    })
                }, { fontSize: 14, color: Color.White, fontStyle: FontStyle.BOLD })
            }
        }

        Divider({})

        Title3("widgets-title")
        Divider({})

        WidgetRow(
            "widget-care-for-loved-ones", () => { Widget1CareForFamily() },
            "widget-clean-worry-free",     () => { Widget2Cleanup() }
        )

        WidgetRow(
            "widget-rainy-day-ride", () => { Widget3RainyDayRide() },
            "widget-low-power-mode", () => { Widget4LowPower() }
        )

        WidgetRow(
            "widget-headphone-control", () => { Widget5Headphone() },
            "widget-sleep-monitoring",  () => { Widget6Sleep() }
        )

        WidgetRow(
            "widget-event-countdown", () => { Widget7Countdown() },
            "widget-focus-mode",      () => { Widget8FocusMode() }
        )

        WidgetRow(
            "widget-current-schedule", () => { Widget9Schedule() },
            "widget-anti-addiction",   () => { Widget10AntiAddiction() }
        )
    }
}
}



// ============================================================================
// v2 WIDGETS — accurate implementations from user descriptions
// ============================================================================

// --- Widget 1: Care for Loved Ones (weather + quick dial) ---

@memo
function Widget1CareForFamily() {
    WidgetShell({ gradient: widgetBlueGradient }) {
        WidgetContent(undefined) {
            Row2(undefined) {
                Text("31", { fontSize: FONT_HERO, color: Color.White, fontStyle: FontStyle.BOLD })
                IconByPathSVG(ICON_HERO, SvgIcons.Sun, { foreground: Color.create(0xF7CE00) })
            }
            Text("Shenzhen", { fontSize: 12, color: Color.create(0xCCFFFFFF) })
            IconLabel(SvgIcons.Thermometer, 14, tr("high-temp-warning"), Color.create(0xF7CE00), Color.create(0xF7CE00), { fontSize: 13, fontStyle: FontStyle.BOLD })
            Row1(undefined) {
                Text(tr("cold-index-moderate"), { fontSize: 11, color: Color.create(0xBBFFFFFF) })
            }
        }
        FooterRow(undefined) {
            Button({
                buttonView: ButtonViewType.Empty,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.create(0x4A88EE),
                onClick: () => {}
            }) {
                Column({
                    color: Color.Transparent,
                    sizePolicy: SizePolicy.Wrapped,
                    padding: indents(0, 10),
                }) {
                    Text(tr("care"), { fontSize: 10, color: Color.White })
                    Text(tr("now"), { fontSize: 18, color: Color.White })
                }
            }
            RoundIconButton(38, 24, SvgIcons.Phone, Color.create(0x4A88EE), Color.White, () => {})
        }
    }
}

// --- Widget 2: Clean Worry-Free (memory cleanup + device batteries) ---

@memo
function Widget2Cleanup() {
    WidgetShell({ gradient: widgetGreenGradient }) {
        TitleRow(undefined) {
            Text(tr("memory-cleanup"), { fontSize: 11, color: Color.create(0xCCFFFFFF) })
        }
        WidgetContent(undefined) {
            Row2(undefined) {
                CircularGaugeCenter(72, undefined, () => {
                    Text(tr("percent-value", ["72"]), { fontSize: FONT_BODY, color: Color.White, fontStyle: FontStyle.BOLD })
                })
                RoundIconButton(52, 26, SvgIcons.Broom, Color.create(0x2E7D32), Color.White, () => {})
            }
        }
        Row3(undefined) {
            CircularGaugeCenter(85, {
                indicatorSize: 36,
                strokeWidth: 3,
                progressColor: Color.create(0xCCFFFFFF),
                trackColor: Color.create(0x33FFFFFF),
            }, () => {
                IconByPathSVG(10, SvgIcons.Phone, { foreground: Color.create(0xCCFFFFFF) })
            })
            CircularGaugeCenter(70, {
                indicatorSize: 36,
                strokeWidth: 3,
                progressColor: Color.create(0xCCFFFFFF),
                trackColor: Color.create(0x33FFFFFF),
            }, () => {
                IconByPathSVG(10, SvgIcons.LetterL, { foreground: Color.create(0xCCFFFFFF) })
            })
            CircularGaugeCenter(60, {
                indicatorSize: 36,
                strokeWidth: 3,
                progressColor: Color.create(0xCCFFFFFF),
                trackColor: Color.create(0x33FFFFFF),
            }, () => {
                IconByPathSVG(10, SvgIcons.LetterR, { foreground: Color.create(0xCCFFFFFF) })
            })
        }
    }
}

// --- Widget 3: Rainy Day Ride (weather + meeting + ride-hailing) ---

@memo
function Widget3RainyDayRide() {
    const lavenderBg: Color = Color.create(0x9B8EC4)
    WidgetShell({ backgroundColor: lavenderBg }) {
        WidgetContent(undefined) {
            Row2(undefined) {
                IconByPathSVG(36, SvgIcons.Moon, { foreground: Color.create(0xF7CE00) })
                Column({
                    color: Color.Transparent,
                    sizePolicy: SizePolicy.Wrapped,
                }) {
                    Text("17 C", { fontSize: 22, color: Color.White, fontStyle: FontStyle.BOLD })
                    Text("Shenzhen", { fontSize: 11, color: Color.create(0xCCFFFFFF) })
                }
            }
            // Meeting info — blockquote style with colored left bar
            TimelineEvent(tr("today-14-15"), tr("project-phase-report"), {
                color: Color.create(0xF7CE00),
                contentGap: 10,
                titleFontSize: 13,
                timeFontSize: 11,
                timeColor: Color.create(0xCCFFFFFF),
            })
        }
        FooterRow(undefined) {
            Button({
                buttonView: ButtonViewType.Empty,
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped,
                padding: indents(12, 6),
                color: Color.create(0xAFA0D4),
                onClick: () => {}
            }) {
                IconLabel(SvgIcons.Car, 18, tr("hail-a-ride"), Color.White, Color.White, { gap: 8, fontSize: 13, fontStyle: FontStyle.BOLD })
            }
        }
    }
}

// --- Widget 4: Low Power Mode (battery saver) ---

@memo
function Widget4LowPower() {
    WidgetShell({ gradient: widgetDeepBlueGradient }) {
        WidgetContent(undefined) {
            IconLabel(SvgIcons.LightningBolt, 18, tr("low-battery"), Color.create(0xFF6B6B), Color.White, { fontSize: 14, fontStyle: FontStyle.BOLD })
            Column({
                contentGap: 4,
                color: Color.Transparent,
                sizePolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
                contentAlignment: Alignment.Center,
            }) {
                Text(tr("percent-value", ["18"]), { fontSize: 36, color: Color.White, fontStyle: FontStyle.BOLD })
                ProgressBar(18, {
height: 8,
                    trackColor: Color.create(0x44FFFFFF),
                    progressColor: Color.create(0xFF6B6B),
                    corners: RoundedCorners.dp(4),
                })
            }
            Text(
                tr("charge-below-20"),
                { fontSize: 10, color: Color.create(0xEEFFFFFF) }
            )
        }
        FooterRow(undefined) {
            Button({
                buttonView: ButtonViewType.Empty,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.create(0x4A88EE),
                onClick: () => {}
            }) {
                IconLabel(SvgIcons.LightningBolt, 14, tr("enable-power-saving"), Color.create(0xFF6B6B), Color.White, { gap: 8, fontSize: 13, fontStyle: FontStyle.BOLD })
            }
        }
    }
}
// --- Widget 5: Headphone Playback Control (earbuds + music) ---
@memo
function Widget5Headphone() {
    const lightBg: Color = Color.create(0xE8E8ED)
    WidgetShell({ backgroundColor: lightBg }) {
        WidgetContent(undefined) {
            Text("Huawei FreeClip 2", {
                fontSize: 14, color: Color.create(0x333333), fontStyle: FontStyle.BOLD
            })
            Column({
                contentGap: 3,
                color: Color.Transparent,
                sizePolicy: SizePolicy.Wrapped,
            }) {
                IconLabel(SvgIcons.LetterL, 12, tr("left-battery", ["47"]), Color.create(0x4CAF50), Color.create(0x555555), { fontSize: 12 })
                IconLabel(SvgIcons.LetterR, 12, tr("right-battery", ["95"]), Color.create(0x4CAF50), Color.create(0x555555), { fontSize: 12 })
            }
        }
        Row2(undefined) {
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                onClick: () => {}
            }) {
                IconTile(SvgIcons.MusicNotes, 18, tr("daily-30"), Color.create(0x3677E6), Color.create(0x555555))
            }
            Container({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                onClick: () => {}
            }) {
                IconTile(SvgIcons.Heart, 18, tr("playlist"), Color.create(0xE53935), Color.create(0x555555))
            }
        }
    }
}

// --- Widget 6: Sleep Monitoring (sleep tracking + alarm) ---

@memo
function Widget6Sleep() {
    WidgetShell({ gradient: widgetPurpleGradient }) {
        WidgetContent(undefined) {
            IconLabel(SvgIcons.Bell, 18, tr("sleep-status"), Color.create(0xF7CE00), Color.White, { fontSize: 14, fontStyle: FontStyle.BOLD })
            Row({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                color: Color.Transparent,
                contentAlignment: Alignment.Center,
                contentGap: 16,
            }) {
                CircularGaugeCenter(82, {
                    progressColor: Color.create(0xF7CE00),
                }, () => {
                    IconByPathSVG(22, SvgIcons.MoonSleep, { foreground: Color.create(0xF7CE00) })
                })
                Column({
                    color: Color.Transparent,
                    sizePolicy: SizePolicy.Wrapped,
                    contentAlignment: Alignment.Center,
                }) {
                    HeroMetric("7h 23m", tr("total-sleep"), { valueFontSize: 28, labelFontSize: 10, labelColor: Color.create(0xCCFFFFFF) })
                }
            }
        }
        FooterRow(undefined) {
            Button({
                buttonView: ButtonViewType.Empty,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.create(0x9575CD),
                onClick: () => {}
            }) {
                IconLabel(SvgIcons.Alarm, 14, tr("set-sleep-alarm"), Color.White, Color.White, { fontSize: 12, fontStyle: FontStyle.BOLD })
            }
        }
    }
}

// --- Widget 7: Event Countdown (days until event + workout) ---

@memo
function Widget7Countdown() {
    WidgetShell({ gradient: widgetDarkGradient }) {
        WidgetContent(undefined) {
            IconLabel(SvgIcons.Calendar, 16, tr("annual-conference"), Color.create(0x64B5F6), Color.White, { fontSize: 13, fontStyle: FontStyle.BOLD })
            Column({
                color: Color.Transparent,
                sizePolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
                contentAlignment: Alignment.Center,
            }) {
                HeroMetric("15", tr("days-until-event"), { valueFontSize: 52, labelFontSize: 12, labelColor: Color.create(0xAAFFFFFF) })
            }
        }
        FooterRow(undefined) {
            Button({
                buttonView: ButtonViewType.Empty,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.create(0x5A3355),
                onClick: () => {}
            }) {
                IconLabel(SvgIcons.RunningPerson, 14, tr("recommended-workout"), Color.White, Color.White, { fontSize: 12, fontStyle: FontStyle.BOLD })
            }
        }
    }
}

// --- Widget 8: Focus Mode (meeting + Do Not Disturb) ---

@memo
function Widget8FocusMode() {
    const warmBg: Color = Color.create(0xC9956B)
    WidgetShell({ backgroundColor: warmBg }) {
        WidgetContent(undefined) {
            IconLabel(SvgIcons.Bell, 14, tr("meeting-schedule"), Color.White, Color.White, { fontSize: 12, fontStyle: FontStyle.BOLD })
            Column({
                contentGap: 4,
                color: Color.Transparent,
                sizePolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
                contentAlignment: Alignment.Center,
            }) {
                Text(tr("design-review"), {
                    fontSize: 16, color: Color.White, fontStyle: FontStyle.BOLD
                })
                Text(tr("today-10-11-am"), {
                    fontSize: 11, color: Color.create(0xEEFFFFFF)
                })
            }
            IconLabel(SvgIcons.Alarm, 12, tr("reminder-5-min"), Color.create(0xF7CE00), Color.create(0xF7CE00), { fontSize: 9 })
        }
        FooterRow(undefined) {
            Button({
                buttonView: ButtonViewType.Empty,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.create(0xD4A574),
                onClick: () => {}
            }) {
                IconLabel(SvgIcons.Moon, 14, tr("start-focus-mode"), Color.White, Color.White, { fontSize: 11, fontStyle: FontStyle.BOLD })
            }
        }
    }
}

// --- Widget 9: Current Schedule (meeting quick-join) ---

@memo
function Widget9Schedule() {
    const lightBg: Color = Color.create(0xF2F2F7)
    WidgetShell({ backgroundColor: lightBg }) {
        WidgetContent(undefined) {
            IconLabel(SvgIcons.Calendar, 14, tr("current-schedule-label"), Color.create(0x3677E6), Color.create(0x333333), { fontSize: 12, fontStyle: FontStyle.BOLD })
            Column({
                contentGap: 3,
                color: Color.Transparent,
                sizePolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
                contentAlignment: Alignment.StartCenter,
            }) {
                Text(tr("sprint-planning"), {
                    fontSize: 14, color: Color.create(0x222222), fontStyle: FontStyle.BOLD
                })
                IconLabel(SvgIcons.Alarm, 12, tr("today-14-1530"), Color.create(0x999999), Color.create(0x666666), { fontSize: 11 })
                IconLabel(SvgIcons.Calendar, 12, "ID: 842-159-307", Color.create(0x999999), Color.create(0x999999), { fontSize: 10 })
            }
        }
        Row2(undefined) {
            Button({
                buttonView: ButtonViewType.Empty,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.create(0xE0E0EA),
                onClick: () => {}
            }) {
                Text(tr("join-meeting"), {
                    fontSize: 11, color: Color.create(0x3677E6), fontStyle: FontStyle.BOLD
                })
            }
            Container({
                width: 24,
                height: 24,
                color: Color.create(0x3677E6),
                corners: RoundedCorners.dp(12),
                alignment: Alignment.Center,
            }) {
                Text("16", {
                    fontSize: 9, color: Color.White, fontStyle: FontStyle.BOLD
                })
            }
        }
    }
}

// --- Widget 10: Anti-Addiction (screen time monitor) ---

@memo
function Widget10AntiAddiction() {
    WidgetShell({ gradient: widgetDarkGradient }) {
        WidgetContent(undefined) {
            IconLabel(SvgIcons.MusicNotes, 16, tr("screen-time-tiktok"), Color.create(0xFF4081), Color.White, { fontSize: 13, fontStyle: FontStyle.BOLD })
            Column({
                contentGap: 6,
                color: Color.Transparent,
                sizePolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
            }) {
                ProgressBar(85, {
height: 6,
                    trackColor: Color.create(0x33FFFFFF),
                    progressColor: Color.create(0xFF9800),
                    corners: RoundedCorners.dp(3),
                })
                Row2(undefined) {
                    Text(tr("daily-2h-30m"), {
                        fontSize: 11, color: Color.create(0xCCFFFFFF)
                    })
                    Text(tr("plus-30m-over"), {
                        fontSize: 11,
                        color: Color.create(0xFF9800),
                        fontStyle: FontStyle.BOLD,
                    })
                }
            }
            Text(tr("app-usage-limit"),
                { fontSize: 10, color: Color.create(0x99FFFFFF) })
        }
        FooterRow(undefined) {
            Button({
                buttonView: ButtonViewType.Empty,
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
                color: Color.create(0x5A3355),
                onClick: () => {}
            }) {
                Text(tr("modify-limit"), {
                    fontSize: 12, color: Color.White, fontStyle: FontStyle.BOLD
                })
            }
        }
    }
}
