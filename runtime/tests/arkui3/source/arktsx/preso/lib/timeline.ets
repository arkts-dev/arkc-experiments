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

import { memo } from "arkui.incremental.runtime.annotations"
import { RepeatByArray, toCallsiteID } from "arkui.incremental.runtime"
import {
    Alignment,
    Color,
    Column,
    Container,
    HorizontalAlignment,
    IconByPathSVG,
    indents,
    RoundedCorners,
    Row,
    SizePolicy,
    stroke,
    Text,
    TextAlignment,
    VerticalAlignment,
} from "arktsx.ui"
import { FontStyle } from "arktsx.graphics"
import { lerpRGB } from "arktsx.ui"
import { DenseSlide } from "./dense"
import { currentSlideTheme, SlideTheme } from "./theme"

// Roadmap timelines — the milestone axis of Chinese corporate status decks:
// accent date ticks over an arrow axis, phase chips colored by status below
// (done / current / planned), and a NOW marker on the current milestone.

/** The lifecycle state of a milestone; the wire names are `done` / `current` / `planned`. */
export enum MilestoneStatus {
    Done = 0,
    Current = 1,
    Planned = 2,
}

/** Maps a [MilestoneStatus] to its wire name. */
export function milestoneStatusToString(status: MilestoneStatus): string {
    switch (status) {
        case MilestoneStatus.Done: return "done"
        case MilestoneStatus.Current: return "current"
        case MilestoneStatus.Planned: return "planned"
        // Unreachable for real enum values; satisfies the exhaustiveness check.
        default: return "planned"
    }
}

/** Parses a milestone status name; throws on an unknown value (the agent-facing boundary). */
export function parseMilestoneStatus(value: string): MilestoneStatus {
    switch (value) {
        case "done": return MilestoneStatus.Done
        case "current": return MilestoneStatus.Current
        case "planned": return MilestoneStatus.Planned
        default: throw new Error(`unknown milestone status "${value}" (expected done, current, or planned)`)
    }
}

/** One milestone on a [Timeline] — a date tick, a phase label, and its status. */
export interface Milestone {
    /** Tick label above the axis, e.g. "7/24". */
    date: string
    /** Phase chip label below the axis; `\n` breaks lines, long lines wrap. */
    label: string
    status: MilestoneStatus
}

/** A milestone in the data-driven schema — same shape as [Milestone] with the status by wire name. */
export interface MilestoneData {
    date: string
    label: string
    status: string
}

/** Converts wire milestones, parsing status names; throws on an unknown status. */
export function milestonesFromData(items: Array<MilestoneData>): Array<Milestone> {
    const milestones: Array<Milestone> = []
    for (let i: int = 0; i < items.length; i++) {
        const item = items[i]
        milestones.push({ date: item.date, label: item.label, status: parseMilestoneStatus(item.status) })
    }
    return milestones
}

// Status chips read the theme's semantic roles, not constants.
//
// The *axis* is semantic and that part was right: done and in-flight mean the
// same thing in any deck, and the reference has no roles for either (its only
// semantic role is `error`), so a theme's `special` section is where they belong
// — which is exactly what preso's themes carry it for.
//
// What was wrong was hardcoding the fills *and* then taking the label ink from
// `theme.textPrimary`. The fills were brightness-independent light tones while
// the ink flipped with the theme, so on any dark deck the labels measured
// **1.08:1** (done) and **1.46:1** (current) — invisible. A semantic colour is
// still a colour a theme has to provide, and it still needs an ink that is
// chosen against it rather than against the page.

/** How far a planned chip is mixed off the page — enough to read as a chip, not a fill. */
const NEUTRAL_CHIP_MIX: double = 0.07

// A filled triangle in a 24×24 box; sized to the axis bar it terminates. A text
// glyph ("▶") sits low in its line box — the head then reads 1–2px below the
// bar — so the head is an icon whose box centers exactly on the bar.
const ARROW_HEAD_PATH = "M5,5 L19,12 L5,19 Z"

@memo
function MilestoneDateCell(milestone: Milestone, size: int): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: 2,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        horizontalAlignment: HorizontalAlignment.Center,
    }) {
        if (milestone.status == MilestoneStatus.Current) {
            Text("NOW", { fontSize: size, color: theme.textPrimary, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD, textAlign: TextAlignment.Center })
        }
        Text(milestone.date, { fontSize: size, color: theme.accent, fontFamily: theme.fontFamily, fontStyle: FontStyle.BOLD, textAlign: TextAlignment.Center })
    }
}

@memo
function MilestoneChipCell(milestone: Milestone, size: int, chipHeight: int): void {
    const theme = currentSlideTheme()
    const fill = milestoneChipFill(theme, milestone.status)
    const labelLines = milestone.label.split("\n")
    if (chipHeight > 0) {
        // Uniform height: every chip matches the tallest (labels center
        // vertically), so the axis reads as one even band.
        Container({
            widthPolicy: SizePolicy.Stretched,
            height: chipHeight,
            backgroundColor: fill,
            stroke: stroke(1, theme.surfaceBorder),
            corners: RoundedCorners.dp(2),
            padding: indents(6, 4),
            alignment: Alignment.Center,
        }) {
            ChipLabelLines(labelLines, size, fill)
        }
    } else {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            backgroundColor: fill,
            stroke: stroke(1, theme.surfaceBorder),
            corners: RoundedCorners.dp(2),
            padding: indents(6, 4),
        }) {
            ChipLabelLines(labelLines, size, fill)
        }
    }
}

/**
 * The fill of a milestone chip.
 *
 * Done and in-flight are the theme's semantic roles. A *planned* chip is the
 * neutral one, and it has to read as a chip: a neutral taken from the surface
 * ladder collapses into the page in any deck whose page and card are the same
 * colour — the flat palettes are exactly that, so the chip was white on a white
 * page with only its hairline to mark it. Mixing the page a little way toward
 * its own text tone gives a faint neutral that differs from the page *by
 * construction*, in either brightness.
 */
export function milestoneChipFill(theme: SlideTheme, status: MilestoneStatus): Color {
    if (status == MilestoneStatus.Done) return theme.positive
    if (status == MilestoneStatus.Current) return theme.attention
    return lerpRGB(NEUTRAL_CHIP_MIX, theme.background, theme.textPrimary)
}

/**
 * The ink for a milestone chip of `fill`.
 *
 * `contrastColor` picks whichever of the two candidates reads better on the fill,
 * and the two candidates are the theme's own page ground and text tone — so the
 * ink stays in the palette while the *choice* is made by contrast. Taking
 * `textPrimary` unconditionally is what made a light semantic fill unreadable in
 * a dark deck.
 *
 * Both candidates flip with the brightness, so the argument order only matters
 * for naming: `contrastColor` compares, it does not assume.
 */
export function milestoneChipInk(theme: SlideTheme, fill: Color): Color {
    return fill.contrastColor(theme.background, theme.textPrimary)
}

/** The chip's label lines, inked against the *chip* rather than against the page. */
@memo
function ChipLabelLines(labelLines: Array<string>, size: int, fill: Color): void {
    const theme = currentSlideTheme()
    const ink = milestoneChipInk(theme, fill)
    Column({
        contentGap: 1,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        horizontalAlignment: HorizontalAlignment.Center,
    }) {
        RepeatByArray(labelLines, (line: string, lineIndex: int): int => lineIndex,
            (line: string, lineIndex: int): void => {
                Text(line, { fontSize: size, color: ink, fontFamily: theme.fontFamily, textAlign: TextAlignment.Center, widthPolicy: SizePolicy.Stretched })
            })
    }
}

@memo
function TimelineAxis(size: int): void {
    const theme = currentSlideTheme()
    Row({
        contentGap: 0,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        verticalAlignment: VerticalAlignment.Center,
    }) {
        Container({ widthPolicy: SizePolicy.Stretched, height: 3, backgroundColor: theme.accentAlt })
        IconByPathSVG(size + 1, ARROW_HEAD_PATH, { foreground: theme.accentAlt })
    }
}

/**
 * A milestone timeline: accent date ticks (with a NOW marker on the current
 * milestone) over an arrow axis, and status-colored phase chips below. Each
 * milestone owns an equal share of the width, so all three rows stay aligned.
 * `size` (0 → captionSize) scales every label — pass a smaller size for
 * eight-milestone axes.
 */
@memo
export function Timeline(milestones: Array<Milestone>, size: int = 0, chipHeight: int = 0): void {
    const theme = currentSlideTheme()
    const labelSize = size > 0 ? size : theme.captionSize
    Column({
        contentGap: theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Row({
            contentGap: 4,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            RepeatByArray(milestones, (milestone: Milestone, index: int): int =>
                // Content+index key: these blocks re-parse options on every streamed
                // updateComponents push and contents shift between pushes — index-only
                // keys would keep stale slots (same hazard as billboard StatRow).
                toCallsiteID(`${milestone.date}|${milestone.label}|${index}`),
                (milestone: Milestone, index: int): void => {
                    MilestoneDateCell(milestone, labelSize)
                })
        }
        // Tick notches bind each date to its chip: date → notch → axis → chip,
        // one aligned column per milestone.
        Row({
            contentGap: 4,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            RepeatByArray(milestones, (milestone: Milestone, index: int): int =>
                // Content+index key: these blocks re-parse options on every streamed
                // updateComponents push and contents shift between pushes — index-only
                // keys would keep stale slots (same hazard as billboard StatRow).
                toCallsiteID(`${milestone.date}|${milestone.label}|${index}`),
                (milestone: Milestone, index: int): void => {
                    Column({
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Wrapped,
                        horizontalAlignment: HorizontalAlignment.Center,
                    }) {
                        Container({ width: 2, height: 6, backgroundColor: currentSlideTheme().accentAlt })
                    }
                })
        }
        TimelineAxis(labelSize)
        Row({
            contentGap: 4,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            RepeatByArray(milestones, (milestone: Milestone, index: int): int =>
                // Content+index key: these blocks re-parse options on every streamed
                // updateComponents push and contents shift between pushes — index-only
                // keys would keep stale slots (same hazard as billboard StatRow).
                toCallsiteID(`${milestone.date}|${milestone.label}|${index}`),
                (milestone: Milestone, index: int): void => {
                    MilestoneChipCell(milestone, labelSize, chipHeight)
                })
        }
    }
}

/** A [DenseSlide] carrying a [Timeline]. */
@memo
export function TimelineSlide(
    title: string,
    milestones: Array<Milestone>,
    subtitle: string = "",
    section: string = "",
    slideNumber: string = "",
    size: int = 0,
    chipHeight: int = 0,
): void {
    DenseSlide(title, (): void => {
        Timeline(milestones, size, chipHeight)
    }, subtitle, section, slideNumber)
}
