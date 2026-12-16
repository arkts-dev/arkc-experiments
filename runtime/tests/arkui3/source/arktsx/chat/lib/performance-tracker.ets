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

import { mutableState, MutableState } from 'arkui.incremental.runtime'
import { Libc } from 'arktsx.libc'

export class PerformanceTracker {
    readonly charsIn: MutableState<long> = mutableState<long>(0)
    readonly charsOut: MutableState<long> = mutableState<long>(0)
    readonly messagesRead: MutableState<int> = mutableState<int>(0)
    readonly messagesWritten: MutableState<int> = mutableState<int>(0)
    readonly timeSinceLastInputMs: MutableState<long> = mutableState<long>(-1)
    readonly processMemoryKB: MutableState<long> = mutableState<long>(0)
    readonly tokenInput: MutableState<long> = mutableState<long>(0)
    readonly tokenOutput: MutableState<long> = mutableState<long>(0)
    readonly tokenTotal: MutableState<long> = mutableState<long>(0)
    readonly externalBytesIn: MutableState<long> = mutableState<long>(0)
    readonly externalBytesOut: MutableState<long> = mutableState<long>(0)
    readonly httpImageBytes: MutableState<long> = mutableState<long>(0)
    readonly httpAudioBytes: MutableState<long> = mutableState<long>(0)

    private lastUserInputTimeUs: long = 0

    onMessageRead(charsCount: int): void {
        this.messagesRead.value = this.messagesRead.value + 1
        this.charsIn.value = this.charsIn.value + charsCount
        this.processMemoryKB.value = Libc.getProcessMemoryRSS()
        if (this.lastUserInputTimeUs > 0) {
            this.timeSinceLastInputMs.value = (Libc.gettimeofday_us() - this.lastUserInputTimeUs) / 1000
        }
    }

    onMessageWritten(charsCount: int): void {
        this.messagesWritten.value = this.messagesWritten.value + 1
        this.charsOut.value = this.charsOut.value + charsCount
    }

    recordUserInput(): void {
        this.lastUserInputTimeUs = Libc.gettimeofday_us()
        this.timeSinceLastInputMs.value = 0
    }

    tickTimer(): void {
        if (this.lastUserInputTimeUs > 0) {
            this.timeSinceLastInputMs.value = (Libc.gettimeofday_us() - this.lastUserInputTimeUs) / 1000
        }
        this.processMemoryKB.value = Libc.getProcessMemoryRSS()
    }

    updateFromServiceMessage(data: jsonx.JsonElement): void {
        const tokens = data.tryGetElement('tokens')
        if (tokens !== undefined && tokens.jsonType === jsonx.JsonType.JsonObject) {
            const input = tokens.tryGetElement('input')
            const output = tokens.tryGetElement('output')
            const total = tokens.tryGetElement('total')
            if (input) this.tokenInput.value = input.asDouble().toLong()
            if (output) this.tokenOutput.value = output.asDouble().toLong()
            if (total) this.tokenTotal.value = total.asDouble().toLong()
        }
        const traffic = data.tryGetElement('externalTraffic')
        if (traffic !== undefined && traffic.jsonType === jsonx.JsonType.JsonObject) {
            const bytesIn = traffic.tryGetElement('bytesIn')
            const bytesOut = traffic.tryGetElement('bytesOut')
            if (bytesIn) this.externalBytesIn.value = bytesIn.asDouble().toLong()
            if (bytesOut) this.externalBytesOut.value = bytesOut.asDouble().toLong()
        }
    }

    onHttpBytesDownloaded(url: string, bytes: int): void {
        const lower = url.toLowerCase()
        const isImage = lower.includes('.jpg') || lower.includes('.jpeg') || lower.includes('.png') ||
            lower.includes('.gif') || lower.includes('.webp') || lower.includes('.bmp') ||
            lower.includes('.svg') || lower.includes('loremflickr')
        const isAudio = lower.includes('.mp3') || lower.includes('.wav') || lower.includes('.ogg') ||
            lower.includes('.flac') || lower.includes('.m4a') || lower.includes('.aac')
        if (isImage) {
            this.httpImageBytes.value = this.httpImageBytes.value + bytes
        } else if (isAudio) {
            this.httpAudioBytes.value = this.httpAudioBytes.value + bytes
        }
    }
}
