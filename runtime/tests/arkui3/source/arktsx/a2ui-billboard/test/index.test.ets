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

// The package test entry point.
//
// arkui3 test runs one file: test/index.test.ets if it exists, else test/main.test.ets,
// else whichever .test.ets the directory lists first — so without this file the suites
// beside it never ran while the harness still reported success. Each file keeps its
// own main(), so it stands alone too. waitForCompletion is what a suite whose body
// awaits needs: calling an async main() bare registers nothing and runs nothing.

import { main as t_billboard_catalog } from "./billboard-catalog.test"
import { main as t_billboard_judge } from "./billboard-judge.test"
import { main as t_billboard_surface } from "./billboard-surface.test"

export function main(): void {
    waitForCompletion(async () => {
        t_billboard_catalog()
        t_billboard_judge()
        t_billboard_surface()
    })
}
