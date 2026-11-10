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

import { DiagramModel } from "../model/diagram"

// Mermaid gantt. Task lines are `name : status?, id, start, duration` where
// status is optional (`done`/`active`/`crit`/`milestone`) and start is a date
// or `after <id>` (a dependency on an earlier task's end). End days are tracked
// per id so `after` resolves to the referenced task's end; forward references
// only (a task must be declared before it is depended on, matching mermaid).
export function parseGantt(diagram: DiagramModel, lines: string[]): void {
    let currentSection = ""
    const taskEnd: Map<string, float> = new Map<string, float>()
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i].trim()
        if (line.length === 0 || line.startsWith("%%")) continue
        if (line.startsWith("gantt")) continue
        if (line.startsWith("title ")) {
            diagram.ganttTitle = line.substring(6).trim()
            continue
        }
        if (line.startsWith("dateFormat")) continue
        if (line.startsWith("axisFormat")) continue
        if (line.startsWith("section ")) {
            currentSection = line.substring(8).trim()
            continue
        }
        parseGanttTask(line, currentSection, diagram, taskEnd)
    }
}

function parseGanttTask(line: string, section: string, diagram: DiagramModel, taskEnd: Map<string, float>): void {
    const colon = line.indexOf(":")
    if (colon < 0) return
    const name = line.substring(0, colon).trim()
    const rest = line.substring(colon + 1).trim()
    if (name.length === 0 || rest.length === 0) return
    const parts = rest.split(",")
    if (parts.length === 0) return

    let id = ""
    let startText = ""
    let durationText = ""
    let milestone = false

    const first = parts[0].trim()
    if (first === "done" || first === "active" || first === "crit") {
        id = parts.length > 1 ? parts[1].trim() : ""
        startText = parts.length > 2 ? parts[2].trim() : ""
        durationText = parts.length > 3 ? parts[3].trim() : ""
    } else if (first === "milestone") {
        milestone = true
        id = parts.length > 1 ? parts[1].trim() : ""
        startText = parts.length > 2 ? parts[2].trim() : ""
        durationText = "0"
    } else {
        id = first
        startText = parts.length > 1 ? parts[1].trim() : ""
        durationText = parts.length > 2 ? parts[2].trim() : ""
    }

    const startDay = resolveStart(startText, taskEnd)
    const duration = parseDuration(durationText)
    if (id.length > 0) taskEnd.set(id, startDay + duration)
    diagram.ganttTasks.push({
        name: name,
        section: section,
        startDay: startDay.toInt(),
        durationDays: duration,
        milestone: milestone,
    })
}

function resolveStart(startText: string, taskEnd: Map<string, float>): float {
    const trimmed = startText.trim()
    if (trimmed.startsWith("after ")) {
        const reference = trimmed.substring(6).trim()
        const end = taskEnd.get(reference)
        if (end !== undefined) return end
        return 0
    }
    return dateToDay(trimmed).toFloat()
}

function dateToDay(dateText: string): int {
    const parts = dateText.trim().split("-")
    if (parts.length < 3) return 0
    const year = parseIntSafe(parts[0])
    const month = parseIntSafe(parts[1])
    const day = parseIntSafe(parts[2])
    return year * 365 + (month - 1) * 30 + day
}

function parseIntSafe(text: string): int {
    const trimmed = text.trim()
    if (trimmed.length === 0) return 0
    const parsed = parseInt(trimmed, 10)
    if (Number.isNaN(parsed)) return 0
    return parsed.toInt()
}

function parseDuration(text: string): float {
    const trimmed = text.trim()
    if (trimmed.length === 0) return 0
    const unit = trimmed.substring(trimmed.length - 1)
    const numberText = trimmed.substring(0, trimmed.length - 1)
    let value: double = 0
    if (numberText.length > 0) value = Number.parseFloat(numberText)
    if (unit === "w" || unit === "W") return (value * 7).toFloat()
    if (unit === "M") return (value * 30).toFloat()
    return value.toFloat()
}
