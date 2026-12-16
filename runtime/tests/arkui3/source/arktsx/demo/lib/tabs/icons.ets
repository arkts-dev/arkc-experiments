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
    Column,
    DataLoader,
    Row,
    Text,
    Container,
    Color,
    SizePolicy,
    indents,
    Alignment,
    ScrollableColumn,
    RoundedCorners,
    IconByPathSVG,
    AnimatedSVG,
    StableLayer,
    UseFlowLayout,
    Orientation,
    tr,
} from "arktsx.ui"
import { Repeat, remember } from "arkui.incremental.runtime"
import {
    SvgIcons,
} from "arktsx.ui"
import { readFileSync } from "arktsx.io"
import { $r } from "../res/resources"
import { Title, Title3 } from "../utils/headers"

/** Descriptive entry for one icon in the gallery. */
interface IconEntry {
    name: string
    path: string
}

const ICONS_PER_ROW: int = 5

const ICON_ENTRIES: IconEntry[] = [
    { name: "arrow-up", path: SvgIcons.ArrowUp },
    { name: "arrow-down", path: SvgIcons.ArrowDown },
    { name: "arrow-left", path: SvgIcons.ArrowLeft },
    { name: "arrow-right", path: SvgIcons.ArrowRight },
    { name: "letter-l", path: SvgIcons.LetterL },
    { name: "letter-r", path: SvgIcons.LetterR },

    { name: "phone", path: SvgIcons.Phone },

    { name: "broom", path: SvgIcons.Broom },
    { name: "clock", path: SvgIcons.Clock },
    { name: "alarm", path: SvgIcons.Alarm },
    { name: "bell", path: SvgIcons.Bell },
    { name: "car", path: SvgIcons.Car },
    { name: "music-notes", path: SvgIcons.MusicNotes },
    { name: "heart", path: SvgIcons.Heart },
    { name: "star", path: SvgIcons.Star },
    { name: "moon", path: SvgIcons.Moon },
    { name: "sun", path: SvgIcons.Sun },
    { name: "moon-sleep", path: SvgIcons.MoonSleep },
    { name: "running-person", path: SvgIcons.RunningPerson },
    { name: "shopping-cart", path: SvgIcons.ShoppingCart },
    { name: "calendar-icon", path: SvgIcons.Calendar },
    { name: "lightning-bolt", path: SvgIcons.LightningBolt },
    { name: "thermometer", path: SvgIcons.Thermometer },
    { name: "vertical-timeline-point", path: SvgIcons.VerticalTimelinePoint },

    { name: "copy", path: SvgIcons.Copy },
    { name: "paste", path: SvgIcons.Paste },
    { name: "delete", path: SvgIcons.Delete },
    { name: "power", path: SvgIcons.Power },
    { name: "save", path: SvgIcons.Save },
    { name: "load", path: SvgIcons.Load },

    { name: "spinner", path: SvgIcons.Spinner },
    { name: "idle", path: SvgIcons.Idle },
    { name: "error", path: SvgIcons.Error },

    { name: "microphone", path: SvgIcons.Microphone },

    { name: "check", path: SvgIcons.Check },
    { name: "add", path: SvgIcons.Add },
    { name: "search", path: SvgIcons.Search },
    { name: "menu", path: SvgIcons.Menu },
    { name: "settings", path: SvgIcons.Settings },
    { name: "home", path: SvgIcons.Home },
    { name: "info", path: SvgIcons.Info },
    { name: "person", path: SvgIcons.Person },
    { name: "lock", path: SvgIcons.Lock },
]
/**
 * Renders a single icon cell: an icon within a rounded container,
 * with its name displayed underneath.
 */
@memo
function IconCell(entry: IconEntry): void {
    Column({
        contentGap: 4,
        widthPolicy: SizePolicy.Fixed,
        heightPolicy: SizePolicy.Wrapped,
        contentAlignment: Alignment.Center,
        widthSpec: "64",
        padding: indents(4),
    }) {
        Container({
            width: 48,
            height: 48,
            color: Color.gray(245),
            corners: RoundedCorners.dp(8),
            alignment: Alignment.Center,
        }) {
            IconByPathSVG(28, entry.path, { foreground: Color.SteelBlue })
        }
        Text(tr(entry.name), { fontSize: 9, color: Color.Gray })
    }
}

/**
 * Renders a single row of icon cells.
 */
@memo
function IconRow(entries: IconEntry[], start: int, count: int): void {
    Row({
        contentGap: 6,
        padding: indents(2, 0),
        sizePolicy: SizePolicy.Wrapped,
    }) {
        Repeat(count, (idx: int) => {
            IconCell(entries[start + idx])
        })
    }
}

/**
 * Tab that renders all predefined icon SVGs from the icon library
 * so you can visually verify each one.
 */
@memo
export function TabIcons(): void {
    // Loaded at function scope (not module scope) — module-level I/O breaks the
    // OHOS AOT compiler.
    const BUS_CARD_SVG: string = remember(() => readFileSync(DataLoader.assetPath($r.raw.svg.busCard)))
    const DIAL_CARD_SVG: string = remember(() => readFileSync(DataLoader.assetPath($r.raw.svg.dialCard)))
    const CHECK_CARD_SVG: string = remember(() => readFileSync(DataLoader.assetPath($r.raw.svg.checkCard)))
    Column({
        contentGap: 6,
        color: Color.Transparent,
        padding: indents(8),
    }) {
        Title("svg-icon-library")

        ScrollableColumn({
            contentGap: 4,
            sizePolicy: SizePolicy.Stretched,
            padding: indents(0, 0, 8, 0),
        }) {
            // --- Navigation ---
            Title3("icon-nav")
            IconRow(ICON_ENTRIES, 0, 4)
            IconRow(ICON_ENTRIES, 4, 2)

            // --- Communication ---
            Title3("icon-comm")
            IconRow(ICON_ENTRIES, 6, 1)

            // --- Objects ---
            Title3("icon-objects")
            IconRow(ICON_ENTRIES, 7, 5)
            IconRow(ICON_ENTRIES, 12, 5)
            IconRow(ICON_ENTRIES, 17, 5)
            IconRow(ICON_ENTRIES, 22, 2)

            // --- Actions ---
            Title3("icon-actions")
            IconRow(ICON_ENTRIES, 24, 5)
            IconRow(ICON_ENTRIES, 29, 1)

            // --- Status ---
            Title3("icon-status")
            IconRow(ICON_ENTRIES, 30, 3)

            // --- Devices ---
            Title3("icon-devices")
            IconRow(ICON_ENTRIES, 33, 1)

            // --- UI Helpers ---
            Title3("icon-ui-helpers")
            IconRow(ICON_ENTRIES, 34, 5)
            IconRow(ICON_ENTRIES, 39, 4)

            // --- Animated SVG ---
            Title3("Animated SVG")
            Row({
                contentGap: 20,
                padding: indents(2, 0),
                sizePolicy: SizePolicy.Wrapped,
            }) {
                AnimatedSVG(BUS_CARD_SVG, { width: 80, height: 80 })
                AnimatedSVG(DIAL_CARD_SVG, { width: 80, height: 80 })
                AnimatedSVG(CHECK_CARD_SVG, { width: 80, height: 80 })
            }
        }
    }
}
