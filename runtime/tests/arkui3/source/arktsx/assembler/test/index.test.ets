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
// arkui3 test runs one file: it prefers test/index.test.ets, then test/main.test.ets, and
// otherwise takes whichever .test.ets the directory lists first. With no entry here the
// suites beside this one never ran, while the harness still reported success. Each file
// keeps its own main(), so it stands alone as well; this only runs them in one process.

import { main as t_assembler } from "./assembler.test"
import { main as t_hostcall } from "./hostcall.test"

export function main(): void {
    t_assembler()
    t_hostcall()
}
