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

import { main as t_ai_config } from "./ai-config.test"

export function main(): void {
    waitForCompletion(async () => {
        t_ai_config()
        // concurrent.test.ets is deliberately not called: it awaits live model and
        // speech services (AIController.generateText/translate/generateSpeech), so it
        // cannot pass where those are unreachable. It stays in the tree — re-enable it
        // by importing and calling it here, where the services are available.
    })
}
