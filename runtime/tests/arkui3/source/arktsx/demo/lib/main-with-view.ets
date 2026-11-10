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

// Standalone entry-point file for the "mainWithView" launch mode.
// arkts run resolves the entry point from the source file path, so each
// launchable entry needs its own file. This file mirrors the body of the
// former `mainWithView()` function exported from main.ets.

import { AppEntry, sleep } from "arktsx.ui"
import { Libc } from "arktsx.libc"
import { Process } from "arktsx.io"
import { DemoUserView } from "./main"

function isHeadless(): boolean {
    return Process.current().getEnv("HEADLESS") == "1" ? true : false
}

export function main(): void {
    let iterations = isHeadless() ? 10 : -1
    const app = AppEntry.start(new DemoUserView(1024, 768))
    while (AppEntry.enter(app) && iterations != 0) {
        sleep(1)
        if (iterations > 0) iterations--
    }
    AppEntry.stop(app)
    Libc.exit(0)
}
