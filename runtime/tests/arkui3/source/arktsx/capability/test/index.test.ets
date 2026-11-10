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

// The package's test entry point, for the same reason `../deal-ui/test/index.test.ets`
// carries one: `arkui3 test` runs **one** file, choosing `test/index.test.ets` when it
// exists and otherwise whichever `.test.ets` the directory lists first. With no
// aggregator here the harness ran `acquisition.test.ets` and nothing else — seven
// tests green and the six suites beside it, the app-capability store and the
// reflection proposals among them, never executed at all.
//
// Each file still exports its own `main()`, so it remains runnable on its own; this
// only puts them in one process, in the order a reader would want: the language and
// its execution first, then the AST and numeric work the compiler rests on, then
// what the package acquires, proposes and stores.

import { main as testLanguage } from "./language.test"
import { main as testExecution } from "./execution.test"
import { main as testAst } from "./ast.test"
import { main as testNumeric } from "./numeric.test"
import { main as testAcquisition } from "./acquisition.test"
import { main as testReflection } from "./proposal.test"
import { main as testAppCapabilities } from "./app-capabilities.test"

export function main(): void {
    testLanguage()
    testExecution()
    testAst()
    testNumeric()
    testAcquisition()
    testReflection()
    testAppCapabilities()
}
