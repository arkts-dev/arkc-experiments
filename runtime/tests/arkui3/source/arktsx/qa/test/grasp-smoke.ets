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

// Live smoke entry for the in-app qa runner (M6 verification): boots the
// selfhost counter app headless with OnQaSpecServer() embedded and then
// idles until driven over grasp. Run it as
//
//   GRASP_PROXY=qa-smoke@localhost:<port> \
//   LD_LIBRARY_PATH=../.packages arkts run test/grasp-smoke.ets --no-build
//
// then from the CLI: `grasp query qa-smoke '{"selector":...}'` and
// `grasp qa_run qa-smoke fixtures/specs/counter.spec.json`.

import { memo } from "arkui.incremental.runtime.annotations"
import { ApplicationContext, RunApplication, getGraspProxyEnv } from "arktsx.ui"
import { Libc } from "arktsx.libc"
import { OnQaSpecServer } from "arktsx.qa"
import { QaSelfhostApp } from "./selfhost.test"

@memo
function QaGraspSmokeApp(context: ApplicationContext): void {
    OnQaSpecServer()
    QaSelfhostApp(context)
}

export function main(): void {
    Libc.initCrashHandlers()
    RunApplication(QaGraspSmokeApp, {
        appTitle: "qa-grasp-smoke",
        frameWidth: 300,
        frameHeight: 200,
        headless: true,
        maxIterations: 100000,
        graspUrl: getGraspProxyEnv(),
    })
}
