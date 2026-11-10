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
import { OS, Platform } from "arktsx.graphics"
import { registerGav1Backend } from "arktsx.video-codec-gav1"
import { runSweep, SweepOptions } from "./sweepDriver"
import { walkJsonFiles } from "./fileWalker"

// Module scope so the sweep registers the AV1 backend before any Video case
// renders (same gate as main.ets: no OHOS prebuilt yet, and the peer loads
// the .so only at first class use).
if (Platform.os !== OS.OpenHarmony) {
    registerGav1Backend()
}

// Relative to the package dir (the runtime CWD when launched via `npm run sweep`).
const DEFAULT_DIR = "../../../hq-a2ui/A2UIRender/entry/src/main/resources/rawfile"

function envInt(name: string, def: int): int {
    const v = Process.current().getEnv(name)
    if (v.length === 0) return def
    const parsed = parseInt(v)
    if (isNaN(parsed)) return def
    return parsed.toInt()
}

function stripTrailingSlash(s: string): string {
    if (s.length === 0) return s
    return s.charCodeAt(s.length - 1) === 47 ? s.substring(0, s.length - 1) : s // '/'
}

/**
 * Headless entry: walks `A2UI_CASES_DIR` (default: the hq-a2ui rawfile corpus),
 * feeds every `.json` file through the real arktsx.a2ui pipeline, classifies each
 * OK / EMPTY / CRASH / PARSE_ERROR, prints a per-file log + summary, and writes
 * build/a2ui-sweep-report.json for the GUI browser to read.
 */
export function main(): void {
    Libc.initCrashHandlers()
    const envDir = Process.current().getEnv("A2UI_CASES_DIR")
    const dir = stripTrailingSlash(envDir.length > 0 ? envDir : DEFAULT_DIR)
    const files = walkJsonFiles(dir)
    const options: SweepOptions = {
        frameWidth: envInt("A2UI_WIDTH", 400),
        frameHeight: envInt("A2UI_HEIGHT", 800),
        emptyThreshold: envInt("A2UI_EMPTY_THRESHOLD", 40),
    }
    console.log(`[A2UI-SWEEP] dir=${dir} files=${files.length}`)
    runSweep(files, dir, options)
}
