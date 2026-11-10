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

import { Libc } from "arktsx.libc"
import { Process } from "arktsx.io"
import { runOneFile, SweepOptions } from "./sweepDriver"

function envInt(name: string, def: int): int {
    const v = Process.current().getEnv(name)
    if (v.length === 0) return def
    const parsed = parseInt(v)
    if (isNaN(parsed)) return def
    return parsed.toInt()
}

/**
 * Single-file entry: runs exactly the file named by `A2UI_CASES_FILE` (relative to
 * `A2UI_CASES_BASE` for display) through a fresh arktsx.a2ui pipeline and prints a
 * machine-readable result line. Invoked once per file by `scripts/sweep.sh` so each
 * file gets its own process — isolating crashes (the incremental runtime does not
 * recover once a render throws). The app exits via `control.exitApp()`.
 */
export function main(): void {
    Libc.initCrashHandlers()
    const file = Process.current().getEnv("A2UI_CASES_FILE")
    const base = Process.current().getEnv("A2UI_CASES_BASE")
    const options: SweepOptions = {
        frameWidth: envInt("A2UI_WIDTH", 400),
        frameHeight: envInt("A2UI_HEIGHT", 1200),
        emptyThreshold: envInt("A2UI_EMPTY_THRESHOLD", 40),
    }
    runOneFile(file, base, options)
}
