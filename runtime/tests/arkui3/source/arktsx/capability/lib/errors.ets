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

/**
 * A rejected extension. `phase` and the position exist because the error text is
 * not just a diagnostic — it is the *repair signal* handed back to whatever wrote
 * the source (a model, a human, a previous generation).
 */
export class ExtensionError extends Error {
    readonly phase: string
    readonly line: int
    readonly column: int

    constructor(phase: string, message: string, line: int = 0, column: int = 0) {
        super(`[${phase}] ${line}:${column}: ${message}`)
        this.phase = phase
        this.line = line
        this.column = column
    }
}
