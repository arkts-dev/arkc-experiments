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

/**
 * Headless spec backend — runs a spec against a registered app in this
 * process. RunApplication blocks the process event loop until the app
 * exits (one app per process — same rule as the framework headless and
 * a2ui stress entries), so this returns the result via the lastResult()
 * accessor after it returns, along with the process exit code.
 */

import { ApplicationContext, ApplicationOptions, RunApplication } from "arktsx.ui"
import { QaSpec, SpecSetupKind, specSetupKindToString } from "./spec"
import { runSpec, SpecResult, SpecRunOptions } from "./runner"
import { QaSession } from "./session"

/**
 * Launches a registered app — no reflection in ArkTS, so apps register by
 * name. This is a launcher (not the @memo builder itself) because the memo
 * transform rewrites a @memo function's signature at its declaration site:
 * a builder can only be passed to RunApplication as a direct reference in
 * the module that declares (or imports) it, never through a typed variable.
 * Registrants close over their builder:
 *
 *   registerQaApp("my-app", (options: ApplicationOptions): void => {
 *       RunApplication(MyApp, options)
 *   })
 */
export type QaAppLauncher = (options: ApplicationOptions) => void

// App registry: populated by registerQaApp() from app/test code that links
// this package. This is process-wide service state (like the framework's
// peer registries), not render state — the module-level-variable rule
// targets @memo render scope.
const appRegistry = new Map<string, QaAppLauncher>()

export function registerQaApp(name: string, launch: QaAppLauncher): void {
    appRegistry.set(name, launch)
}

export function hasQaApp(name: string): boolean {
    return appRegistry.has(name)
}

export function listQaApps(): string[] {
    const names: string[] = []
    appRegistry.forEach((launch: QaAppLauncher, name: string) => {
        names.push(name)
    })
    return names
}

// Last-run result, encapsulated in a class instance rather than a bare
// module-level `let` (Coding Standards: no mutable module-level variables;
// class instances with private fields are the sanctioned form). Same nature
// as appRegistry above: process-wide backend state, not render state.
class QaBackendState {
    private result: SpecResult | undefined = undefined

    lastResult(): SpecResult | undefined {
        return this.result
    }

    clearResult(): void {
        this.result = undefined
    }

    setResult(result: SpecResult): void {
        this.result = result
    }
}
const backendState = new QaBackendState()

/** Result of the last runSpecHeadless — valid after it returns. */
export function lastSpecResult(): SpecResult | undefined {
    return backendState.lastResult()
}

/**
 * Run one spec headless. Blocks until the app exits; returns the process
 * exit code (0 = pass). maxIterations is computed from the spec's step
 * budgets (plus slack) so a wedged step ends the app instead of hanging
 * the process — every step is bounded by its own frame budget, so the
 * loop bound only needs to cover the sum.
 */
export function runSpecHeadless(spec: QaSpec, runOptions?: SpecRunOptions): int {
    if (spec.setup.kind !== SpecSetupKind.EtsApp) {
        console.error(
            `[QA SPEC ${spec.name}] setup kind '${specSetupKindToString(spec.setup.kind)}' ` +
            "needs a running app shell — run it over grasp (qa_run) instead")
        return 2
    }
    const appName = spec.setup.app!
    const launch = appRegistry.get(appName)
    if (launch === undefined) {
        const known = listQaApps().join(", ")
        console.error(`[QA SPEC ${spec.name}] no app registered as '${appName}' (known: ${known})`)
        return 2
    }

    backendState.clearResult()
    let exitCode: int = 1

    // Bounded loop: each step's auto-wait is bounded by its frame budget;
    // the event-loop bound covers their sum plus generous slack for
    // re-renders between steps.
    let budget: int = 0
    for (let i: int = 0; i < spec.steps.length; i++) {
        budget += spec.steps[i].timeoutFrames ?? spec.options.timeoutFrames ?? 60
    }
    const maxIterations = budget * 4 + 2000

    const options: ApplicationOptions = {
        appTitle: `qa-spec-${spec.name}`,
        frameWidth: spec.setup.frameWidth ?? 400,
        frameHeight: spec.setup.frameHeight ?? 300,
        fontScale: spec.setup.fontScale ?? 1.0,
        headless: true,
        maxIterations: maxIterations,
        onInitApp: (appContext: ApplicationContext): void => {
            const control = appContext.getApplicationControl()
            control.setTestMode(true)
            const session = new QaSession(control, appContext.getDispatcher())
            appContext.getDispatcher().setTimeout((): void => {
                runSpec(session, spec, runOptions)
                    .then((result: SpecResult): void => {
                        backendState.setResult(result)
                        exitCode = result.passed ? 0 : 1
                    })
                    .catch((e: Error): void => {
                        console.error(`[QA SPEC ${spec.name}] runner crashed: ${e.message}`)
                        exitCode = 1
                    })
                    .finally((): void => {
                        session.requestExit()
                    })
            }, 100)
        },
    }
    launch(options)

    return exitCode
}
