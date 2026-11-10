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
import { Text, Column, Color, indents, SizePolicy, roundedCorners } from 'arktsx.ui'
import { PerformanceTracker } from './performance-tracker'

function formatBytes(bytes: long): string {
    if (bytes < 0) return 'n/a'
    if (bytes < 1024) return `${bytes} B`
    if (bytes < 1048576) return `${(bytes.toFloat() / 1024.0).toFixed(1)} KB`
    return `${(bytes.toFloat() / 1048576.0).toFixed(1)} MB`
}

function formatDuration(ms: long): string {
    if (ms < 0) return 'never'
    if (ms < 1000) return `${ms}ms`
    return `${(ms.toFloat() / 1000.0).toFixed(1)}s`
}

@memo
export function PerformanceOverlay(tracker: PerformanceTracker, content?: () => void): void {
    Column({
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 2,
        color: Color.Black.withAlpha(180),
        corners: roundedCorners(8),
        padding: indents(8, 6),
    }) {
        // Reading .value from MutableState makes this reactive - auto re-renders on changes
        Text(`In: ${formatBytes(tracker.charsIn.value)}`, { fontSize: 10, color: Color.White })
        Text(`Out: ${formatBytes(tracker.charsOut.value)}`, { fontSize: 10, color: Color.White })
        Text(`Msgs: ${tracker.messagesRead.value}r/${tracker.messagesWritten.value}w`, { fontSize: 10, color: Color.White })
        Text(`Since input: ${formatDuration(tracker.timeSinceLastInputMs.value)}`, { fontSize: 10, color: Color.White })
        Text(`RSS: ${formatBytes(tracker.processMemoryKB.value * 1024)}`, { fontSize: 10, color: Color.White })
        Text(`HTTP img: ${formatBytes(tracker.httpImageBytes.value)}`, { fontSize: 10, color: Color.rgb(100, 200, 100) })
        Text(`HTTP audio: ${formatBytes(tracker.httpAudioBytes.value)}`, { fontSize: 10, color: Color.rgb(100, 200, 100) })
        if (tracker.tokenTotal.value > 0) {
            Text(`Tokens: ${tracker.tokenInput.value}+${tracker.tokenOutput.value}=${tracker.tokenTotal.value}`, { fontSize: 10, color: Color.rgb(100, 200, 255) })
        }
        if (tracker.externalBytesIn.value > 0 || tracker.externalBytesOut.value > 0) {
            Text(`Ext: ${formatBytes(tracker.externalBytesIn.value)}/${formatBytes(tracker.externalBytesOut.value)}`, { fontSize: 10, color: Color.rgb(255, 200, 100) })
        }
    }
}
