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
import { runOneFileRepair } from "./repairDriver"
import { SweepOptions } from "./sweepDriver"
import { envInt } from "./sweepDriver"

/**
 * Single-file repair-loop entry: runs the file named by `A2UI_CASES_FILE`
 * (relative to `A2UI_CASES_BASE` for display) through assess → auto-fix →
 * re-render → re-assess and prints the [A2UI-REPAIR] summary line. Invoked once
 * per file by `scripts/sweep-repair.sh` so each file gets its own process.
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
    runOneFileRepair(file, base, options)
}
