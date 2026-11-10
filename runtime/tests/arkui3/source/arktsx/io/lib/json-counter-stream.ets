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

import { InteractiveStream } from './stream'

/**
 * InteractiveStream wrapper that counts JSON messages and their serialized sizes.
 * General-purpose: can wrap any InteractiveStream to track traffic at JSON level.
 * Counts messages read (inbound) and written (outbound), plus approximate
 * character sizes computed by serializing JSON elements to strings.
 */
export class JsonCounterStream implements InteractiveStream {
    private delegate: InteractiveStream

    private _messagesRead: int = 0
    private _messagesWritten: int = 0
    private _charsRead: long = 0
    private _charsWritten: long = 0

    constructor(delegate: InteractiveStream) {
        this.delegate = delegate
    }

    async read(): Promise<jsonx.JsonElement | undefined> {
        const element = await this.delegate.read()
        if (element !== undefined) {
            this._messagesRead++
            this._charsRead += JSON.stringifyJsonElement(element).length
        }
        return element
    }

    async write(element: jsonx.JsonElement): Promise<int> {
        this._messagesWritten++
        this._charsWritten += JSON.stringifyJsonElement(element).length
        return this.delegate.write(element)
    }

    close(): void {
        this.delegate.close()
    }

    get messagesRead(): int {
        return this._messagesRead
    }

    get messagesWritten(): int {
        return this._messagesWritten
    }

    get charsRead(): long {
        return this._charsRead
    }

    get charsWritten(): long {
        return this._charsWritten
    }

    resetCounters(): void {
        this._messagesRead = 0
        this._messagesWritten = 0
        this._charsRead = 0
        this._charsWritten = 0
    }
}
