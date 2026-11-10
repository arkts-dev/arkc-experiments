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

export class Log {
    /**
     * Set to true to enable debug logging.
     *
     * When enabled, messages are logged as errors (console.error) to avoid
     * hilog buffer overflow dropping INFO-level messages. Filter with in console:
     *
     *     hdc shell hilog -b E
     */
    private static readonly DEBUG = false

    private static readonly TAG = '[arktsxcomponent]'

    private static log(msg: string): void {
        if (Log.DEBUG) {
            console.error(`${Log.TAG} ${msg}`)
        } else {
            console.log(`${Log.TAG} ${msg}`)
        }
    }

    /**
     * Always logs to console.
     */
    static info(msg: string): void {
        Log.log(msg)
    }

    /**
     * Returns true if debug logging is enabled.
     */
    static debugEnabled(): boolean {
        return Log.DEBUG
    }

    /**
     * Logs to console when DEBUG is true.
     */
    static debug(msg: string): void {
        if (Log.DEBUG) Log.log(msg)
    }
}
