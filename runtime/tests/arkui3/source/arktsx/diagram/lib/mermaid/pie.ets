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

import { DiagramModel, PieSlice } from "../model/diagram"
import { decodeLabel } from "./lexer"

// Mermaid pie: `pie [title <text>] [showData]` followed by `"label" : value`
// lines. Values carry into the layout, which computes each slice's sweep from
// the total and renders "label (pct%)".
export function parsePie(diagram: DiagramModel, lines: string[]): void {
    const entries: PieSlice[] = []
    for (let i = 0; i < lines.length; i++) {
        const line = lines[i].trim()
        if (line.length === 0 || line.startsWith("%%")) continue
        if (line.startsWith("pie")) {
            const rest = line.substring(3).trim()
            if (rest.startsWith("title ")) {
                diagram.pieTitle = decodeLabel(rest.substring(6).trim())
            }
            // `showData` and any other directive are ignored here
            continue
        }
        if (line.startsWith("title ")) {
            diagram.pieTitle = decodeLabel(line.substring(6).trim())
            continue
        }
        const colon = line.indexOf(":")
        if (colon < 0) continue
        let label = line.substring(0, colon).trim()
        const valueText = line.substring(colon + 1).trim()
        if (label.length === 0 || valueText.length === 0) continue
        if (label.length >= 2 && label.startsWith("\"") && label.endsWith("\"")) {
            label = label.substring(1, label.length - 1)
        }
        const value = parsePieValue(valueText)
        if (value <= 0) continue
        entries.push({ label: decodeLabel(label), value: value })
    }
    for (let i = 0; i < entries.length; i++) {
        diagram.pieSlices.push(entries[i])
    }
}

function parsePieValue(text: string): float {
    const cleaned = text.split(",").join("").trim()
    if (cleaned.length === 0) return 0
    const value = Number.parseFloat(cleaned)
    if (Number.isNaN(value)) return 0
    return value.toFloat()
}
