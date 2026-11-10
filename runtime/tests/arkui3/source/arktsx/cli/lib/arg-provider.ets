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

import { Process } from 'arktsx.io'

export function getArgv(): string[] {
    const raw = Process.current().getEnv("CLI_ARGS")
    if (raw.length === 0) {
        return []
    }
    return tokenize(raw)
}

function tokenize(input: string): string[] {
    const result: string[] = []
    let current: string = ""
    let inSingleQuote: boolean = false
    let inDoubleQuote: boolean = false
    let escaped: boolean = false

    for (let i: int = 0; i < input.length; i++) {
        const ch: string = input[i]

        if (escaped) {
            current += ch
            escaped = false
            continue
        }

        if (ch === "\\") {
            escaped = true
            continue
        }

        if (ch === "'" && !inDoubleQuote) {
            inSingleQuote = !inSingleQuote
            continue
        }

        if (ch === '"' && !inSingleQuote) {
            inDoubleQuote = !inDoubleQuote
            continue
        }

        if ((ch === " " || ch === "\t") && !inSingleQuote && !inDoubleQuote) {
            if (current.length > 0) {
                result.push(current)
                current = ""
            }
            continue
        }

        current += ch
    }

    if (current.length > 0) {
        result.push(current)
    }

    return result
}
