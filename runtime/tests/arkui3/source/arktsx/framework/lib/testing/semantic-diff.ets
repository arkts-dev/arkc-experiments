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

export interface SemanticDiffResult {
    matches: boolean
    linesAdded: int
    linesRemoved: int
    diffText: string
}

export function formatSemanticJSON(json: string): string {
    return JSON.stringify(JSON.parseJsonElement(json), undefined, 2)
}

function splitLines(text: string): string[] {
    const result: string[] = []
    let start = 0
    for (let i = 0; i < text.length; i++) {
        if (text[i] === '\n') {
            result.push(text.substring(start, i))
            start = i + 1
        }
    }
    if (start < text.length) {
        result.push(text.substring(start))
    }
    return result
}

export function compareSemanticJSON(actual: string, expected: string): SemanticDiffResult {
    let actualFormatted: string
    let expectedFormatted: string
    try {
        actualFormatted = formatSemanticJSON(actual)
    } catch (_) {
        actualFormatted = actual
    }
    try {
        expectedFormatted = formatSemanticJSON(expected)
    } catch (_) {
        expectedFormatted = expected
    }

    if (actualFormatted === expectedFormatted) {
        return { matches: true, linesAdded: 0, linesRemoved: 0, diffText: "" }
    }

    const aLines = splitLines(actualFormatted)
    const bLines = splitLines(expectedFormatted)

    if (aLines.length > 2000 || bLines.length > 2000) {
        return {
            matches: false,
            linesAdded: -1,
            linesRemoved: -1,
            diffText: "Diff too large (>2000 lines). Full JSON saved to artifacts."
        }
    }

    const m: int = aLines.length
    const n: int = bLines.length

    // Compute LCS using flat 1D array for dp
    const dp: int[] = []
    for (let ii: int = 0; ii <= m; ii++) {
        for (let jj: int = 0; jj <= n; jj++) {
            if (ii === 0 || jj === 0) {
                dp.push(0)
            } else if (aLines[ii - 1] === bLines[jj - 1]) {
                dp.push(dp[(ii - 1) * (n + 1) + (jj - 1)] + 1)
            } else {
                const up: int = dp[(ii - 1) * (n + 1) + jj]
                const left: int = dp[ii * (n + 1) + (jj - 1)]
                dp.push(up > left ? up : left)
            }
        }
    }

    // Backtrack to collect diff operations
    const ops: int[] = []
    const opLines: string[] = []
    let i: int = m
    let j: int = n
    let added: int = 0
    let removed: int = 0

    while (i > 0 || j > 0) {
        if (i > 0 && j > 0 && aLines[i - 1] === bLines[j - 1]) {
            ops.push(0)
            opLines.push(aLines[i - 1])
            i--
            j--
        } else if (j > 0 && (i === 0 || dp[i * (n + 1) + (j - 1)] >= dp[(i - 1) * (n + 1) + j])) {
            ops.push(1)
            opLines.push(bLines[j - 1])
            added++
            j--
        } else {
            ops.push(2)
            opLines.push(aLines[i - 1])
            removed++
            i--
        }
    }

    if (added === 0 && removed === 0) {
        return { matches: true, linesAdded: 0, linesRemoved: 0, diffText: "" }
    }

    const contextLines: int = 2
    const result: string[] = ["--- expected", "+++ actual", ""]

    let idx: int = ops.length - 1
    while (idx >= 0) {
        if (ops[idx] === 0) {
            idx--
            continue
        }
        const changeStart: int = idx
        while (idx >= 0 && ops[idx] !== 0) {
            idx--
        }
        const changeEnd: int = idx

        let c: int = changeStart + contextLines
        if (c >= ops.length) c = ops.length - 1
        while (c > changeStart) {
            if (ops[c] === 0) {
                result.push("  " + opLines[c])
            }
            c--
        }
        c = changeStart
        while (c > changeEnd) {
            if (ops[c] === 1) {
                result.push("+ " + opLines[c])
            } else if (ops[c] === 2) {
                result.push("- " + opLines[c])
            }
            c--
        }
        c = changeEnd
        const end: int = changeEnd - contextLines + 1
        while (c >= 0 && c >= end) {
            if (ops[c] === 0) {
                result.push("  " + opLines[c])
            }
            c--
        }
        result.push("")
    }

    let diffText = ""
    for (let k: int = 0; k < result.length; k++) {
        diffText += result[k] + "\n"
    }

    return {
        matches: false,
        linesAdded: added,
        linesRemoved: removed,
        diffText: diffText
    }
}
