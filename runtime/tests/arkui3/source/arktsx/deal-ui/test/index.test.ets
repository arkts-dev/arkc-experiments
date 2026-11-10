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

// The package's test entry point.
//
// `arkui3 test` runs **one** file: it looks for `test/index.test.ets` first, then
// `test/main.test.ets`, and only if neither exists falls back to whichever
// `.test.ets` the directory happens to list first. So a package whose suites are
// split across files needs this aggregator to exist by name, or the harness runs
// one arbitrary suite and reports a green build for a fraction of the tests —
// which is what happened here: renaming this file to `deal-ui.test.ets` left the
// two hundred-odd tests below silently unrun.
//
// Each file keeps its own `main()`, so it stands alone as well; this only calls
// them in the order a reader would want them, front end first and the interpreter
// last, since the interpreter is the oracle the compiled tier is compared against.

import { Libc } from "arktsx.libc"
import { main as dealUiTests } from "./deal-ui.test"
import { main as languageTests } from "./language.test"
import { main as styleHatchTests } from "./style-hatch.test"
import { main as testDealFrontEnd } from "./deal.test"
import { main as testDealParser } from "./deal-parse.test"
import { main as testDealCompile } from "./compile.test"
import { main as testDealInterpreter } from "./deal-interp.test"
import { main as testPlaygroundVersions } from "./playground-versions.test"

export function main(): void {
    Libc.initCrashHandlers()
    waitForCompletion(async () => {
        dealUiTests()
        languageTests()
        styleHatchTests()
        testDealFrontEnd()
        // The front end on its own, then the tier that compiles the same
        // statements: the compiled actions are checked against the interpreter
        // action by action, which is the only way the two tiers cannot drift.
        testDealParser()
        testDealCompile()
        // The interpreter: the same tree, executed — and the oracle the compiled
        // actions above are compared against.
        testDealInterpreter()
        testPlaygroundVersions()
        console.log("[TEST] deal-ui tests completed")
    })
}
