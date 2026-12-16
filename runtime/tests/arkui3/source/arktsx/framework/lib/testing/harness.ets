/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

import { memo } from 'arkui.incremental.runtime.annotations'
import { scheduleCallback } from 'arkui.incremental.runtime'
import {
    ApplicationContext,
    ApplicationControl,
    FrameDataOptions,
    RunApplication,
} from "arktsx.ui"
import { FrameData } from "arktsx.graphics"
import { FontLoader } from "../graphics/fonts"
import { DirectBuffer, readFileToBuffer, Dispatcher, existsSync } from "arktsx.io"
import { Process } from "arktsx.io"
import { comparePNGBuffers } from "./image-diff"
import { compareSemanticJSON } from "./semantic-diff"
import { TestOutputWriter } from "./test-output"

/** Exit code set by the test runner; used after RunApplication returns. */
let _testExitCode: int = 0

function reportFailure(app: ApplicationContext, msg: string): void {
    console.error(msg)
    _testExitCode = 1
    app.requestExit()
}

export interface HeadlessTestStep {
    name: string;
    // @SuppressWarnings("optional-interface-property")
    action?: (control: ApplicationControl) => void;
    // @SuppressWarnings("optional-interface-property")
    captureFrame?: boolean;
    // @SuppressWarnings("optional-interface-property")
    captureSemantics?: boolean;
    /**
     * Advance the app loop WITHOUT requesting frame data from the platform.
     * Purely diagnostic: a leak that survives this step still grows while the
     * capture path is never entered, so it lives in the app loop rather than in
     * frame capture/readback.
     */
    // @SuppressWarnings("optional-interface-property")
    skipFrameRequest?: boolean;
}

export enum HeadlessTestMode {
    Validation = "validation",
    Generation = "generation",
}

export interface HeadlessTestOptions {
    testName: string;
    // @SuppressWarnings("optional-interface-property")
    frameWidth?: int;
    // @SuppressWarnings("optional-interface-property")
    frameHeight?: int;
    // @SuppressWarnings("optional-interface-property")
    goldenDir?: string;
    // @SuppressWarnings("optional-interface-property")
    mode?: HeadlessTestMode;
    // @SuppressWarnings("optional-interface-property")
    maxIterations?: int;
    // @SuppressWarnings("optional-interface-property")
    appTitle?: string;
    // @SuppressWarnings("optional-interface-property")
    captureSemantics?: boolean;
    // @SuppressWarnings("optional-interface-property")
    imageDiffThreshold?: number; // tolerated fraction of differing pixels, 0.1 = 10%
    // @SuppressWarnings("optional-interface-property")
    fontScale?: number;
    /** Font files (cwd-relative TTF/OTF paths) registered before the app
        starts, making text rendering machine-independent: the faces shadow
        the platform font manager, so CI runners with a different installed
        font set render exactly what the dev machine rendered into the
        goldens. Each file is also aliased to the platform's default family,
        so default-styled text resolves to it. */
    // @SuppressWarnings("optional-interface-property")
    fontFiles?: string[];
}

class HeadlessTestRunner {
    private steps: HeadlessTestStep[]
    private options: HeadlessTestOptions
    private output: TestOutputWriter
    private mode: HeadlessTestMode
    private control: ApplicationControl
    private dispatcher: Dispatcher
    private stepIndex: int = 0
    private failed: boolean = false

    constructor(
        steps: HeadlessTestStep[],
        options: HeadlessTestOptions,
        output: TestOutputWriter,
        mode: HeadlessTestMode,
        control: ApplicationControl,
        dispatcher: Dispatcher
    ) {
        this.steps = steps
        this.options = options
        this.output = output
        this.mode = mode
        this.control = control
        this.dispatcher = dispatcher
    }

    start(): void {
        this.runNext()
    }

    private runNext(): void {
        if (this.failed || this.stepIndex >= this.steps.length) {
            if (!this.failed) {
                console.log(`[HEADLESS TEST ${this.options.testName}] All steps completed successfully`)
            }
            _testExitCode = this.failed ? 1 : 0
            // Use requestExit (not exitApp) — exitApp calls closeFrame which frees
            // native data, and we're on the Dispatcher worker thread here.
            // The main thread may still be inside drawSync using that data.
            // closeFrame happens later in AppImpl.dispose() on the main thread.
            this.control.requestExit()
            return
        }
        const step = this.steps[this.stepIndex]
        this.stepIndex++
        console.log(`[HEADLESS TEST ${this.options.testName}] Step "${step.name}" starting`)

        // Execute action (inject click, text, etc.)
        const action = step.action
        if (action) {
            console.log(`[HEADLESS TEST ${this.options.testName}] Step "${step.name}" executing action`)
            action(this.control)
        }

        const captureFrame = step.captureFrame ?? true
        const shouldCaptureSemantics = step.captureSemantics ?? this.options.captureSemantics ?? false

        if (step.skipFrameRequest === true) {
            console.log(`[HEADLESS TEST ${this.options.testName}] Step "${step.name}" advancing without a frame request`)
            this.dispatcher.setTimeoutAsync(async () => {
                scheduleCallback(() => { this.runNext() })
            }, 16)
            return
        }

        if (!captureFrame && !shouldCaptureSemantics) {
            console.log(`[HEADLESS TEST ${this.options.testName}] Step "${step.name}" skipping capture`)
            // Advance at a FRAME boundary, not via a bare scheduler hop: a
            // scheduleCallback issued from inside callCallbacks executes in
            // the same drain, so async app work (promise continuations —
            // e.g. rememberReader's read loop) never gets a microtask turn
            // between steps. Waiting one frame yields a full event-loop
            // iteration; nothing is captured (no PNG, no semantics).
            this.control.getFrameDataThen(
                (_frame: FrameData | undefined, _semantics: string | undefined) => {
                    scheduleCallback(() => { this.runNext() })
                },
                { captureSemantics: false } as FrameDataOptions)
            return
        }

        // Request frame via callback
        console.log(`[HEADLESS TEST ${this.options.testName}] Step "${step.name}" requesting frame...`)
        const self = this
        const captureOptions: FrameDataOptions = { captureSemantics: shouldCaptureSemantics }
        this.control.getFrameDataThen((frame: FrameData | undefined, semantics: string | undefined) => {
            if (!frame) {
                console.log(`[HEADLESS TEST ${self.options.testName}] Step "${step.name}" no frame data, skipping`)
                scheduleCallback(() => { self.runNext() })
                return
            }

            let pngBuffer: DirectBuffer | undefined = undefined
            if (captureFrame) {
                pngBuffer = frame.toPNG()
            }

            const semanticsJson = semantics

            self.dispatcher.setTimeoutAsync(async () => {
                await self.processCapture(step, pngBuffer, semanticsJson)
                    .catch((e: Error) => {
                        console.error(`[HEADLESS TEST ${self.options.testName}] Step "${step.name}" uncaught: ${e}\n${e.stack}`)
                        self.failed = true
                        scheduleCallback(() => { self.runNext() })
                    })
            }, 0)
        }, captureOptions)
    }

    private async processCapture(step: HeadlessTestStep, pngBuffer: DirectBuffer | undefined, semanticsJson: string | undefined): Promise<void> {
        const errors: string[] = []

        if (pngBuffer) {
            try {
                if (this.mode === HeadlessTestMode.Generation) {
                    console.log(`[HEADLESS TEST ${this.options.testName}] Saving golden image: ${step.name}.png`)
                    await this.output.saveGoldenImage(step.name, pngBuffer)
                } else {
                    const expectedPath = this.output.goldenImagePath(step.name)
                    if (!existsSync(expectedPath)) {
                        console.log(`[HEADLESS TEST ${this.options.testName}] Golden image not found, generating: ${step.name}.png`)
                        this.output.ensureGoldenDir()
                        await this.output.saveGoldenImage(step.name, pngBuffer)
                    } else {
                        let expectedBuffer: DirectBuffer | undefined = undefined
                        try {
                            expectedBuffer = readFileToBuffer(expectedPath)
                            const threshold = this.options.imageDiffThreshold ?? 0.1
                            const comparison = comparePNGBuffers(pngBuffer, expectedBuffer, threshold)
                            if (!comparison.matches) {
                                await this.output.saveFailureImage(step.name, pngBuffer, expectedBuffer, comparison.diffBitmap)
                                const s = comparison.stats
                                errors.push(
                                    `Image: ${s.diffPercentage.toFixed(2)}% pixels differ (${s.diffPixelCount}/${s.totalPixelCount}, tolerance ${(threshold * 100).toFixed(2)}%)\n` +
                                    `    actual:   ${this.output.failureActualImagePath(step.name)}\n` +
                                    `    expected: ${this.output.failureExpectedImagePath(step.name)}\n` +
                                    `    diff:     ${this.output.failureDiffImagePath(step.name)}`
                                )
                            }
                        } finally {
                            if (expectedBuffer) expectedBuffer.close()
                        }
                    }
                }
            } finally {
                pngBuffer.close()
            }
        }

        if (semanticsJson !== undefined) {
            if (this.mode === HeadlessTestMode.Generation) {
                console.log(`[HEADLESS TEST ${this.options.testName}] Saving golden semantics: ${step.name}.json`)
                this.output.saveGoldenSemantics(step.name, semanticsJson)
            } else {
                const semPath = this.output.goldenSemanticsPath(step.name)
                if (!existsSync(semPath)) {
                    console.log(`[HEADLESS TEST ${this.options.testName}] Golden semantics not found, generating: ${step.name}.json`)
                    this.output.ensureGoldenDir()
                    this.output.saveGoldenSemantics(step.name, semanticsJson)
                } else {
                    const expectedJson = this.output.readGoldenSemantics(step.name)
                    if (expectedJson === undefined) {
                        errors.push(`Failed to read golden semantics: ${semPath}`)
                    } else {
                        const diff = compareSemanticJSON(semanticsJson, expectedJson)
                        if (!diff.matches) {
                            this.output.saveFailureSemantics(step.name, semanticsJson, expectedJson, diff.diffText)
                            errors.push(
                                `Semantics: ${diff.linesAdded + diff.linesRemoved} lines differ (+${diff.linesAdded} added, -${diff.linesRemoved} removed)\n` +
                                `    actual:   ${this.output.failureActualSemanticsPath(step.name)}\n` +
                                `    expected: ${this.output.failureExpectedSemanticsPath(step.name)}\n` +
                                `    diff:     ${this.output.failureDiffSemanticsPath(step.name)}`
                            )
                        }
                    }
                }
            }
        }

        if (errors.length > 0) {
            const msg = `[HEADLESS TEST ${this.options.testName}] Step "${step.name}" FAILED:\n  ` + errors.join("\n  ")
            console.error(msg)
            this.failed = true
        } else {
            console.log(`[HEADLESS TEST ${this.options.testName}] Step "${step.name}" passed`)
        }

        this.runNext()
    }
}

export function runHeadlessTest(
    @memo
    app: (context: ApplicationContext) => void,
    steps: HeadlessTestStep[],
    options: HeadlessTestOptions
): void {
    const generateGolden = Process.current().getEnv("GENERATE_GOLDEN")
    const mode = options.mode ?? (generateGolden.length > 0 ? HeadlessTestMode.Generation : HeadlessTestMode.Validation)
    const goldenDir = options.goldenDir ?? "golden"

    const output = new TestOutputWriter(options.testName, goldenDir)

    if (mode === HeadlessTestMode.Generation) {
        output.ensureGoldenDir()
    }

    console.log(`[HEADLESS TEST ${options.testName}] Starting test in ${mode.valueOf()} mode`)

    // Machine-independent text rendering: register the test's font files
    // before any paragraph is built. The FontCollection consults its asset
    // provider ahead of the platform font manager, so these faces shadow
    // fontconfig/CoreText — CI images without the dev machine's fonts no
    // longer drift through a fontconfig fallback.
    const fontFiles = options.fontFiles
    if (fontFiles !== undefined) {
        const defaultFamily = FontLoader.defaultFamilyName
        for (let i = 0; i < fontFiles.length; i++) {
            // `fontFiles` is written relative to the package a test lives in, but the
            // process is not guaranteed to start there: run the same test from the
            // repository root, or from a CI job's working directory, and the string
            // resolves somewhere else. The registration then fails, the app renders
            // with whatever faces the machine has, and the golden fails on a pixel
            // count that says nothing about the cause — around 1.5% of a text-heavy
            // frame, which is the same size as the regressions a tight tolerance is
            // there to catch, so loosening the threshold cannot absorb it.
            //
            // So the path as given is tried first (it is right when the cwd is right),
            // then the part below its leading `../` steps is looked for under the
            // roots that are plausible here — which is what makes one test work from
            // the package, from `arktsx/`, and from the repository root. And a font
            // that cannot be registered at all is now an error rather than a silent
            // fallback to the platform's fonts: a golden test that renders with
            // different faces than it was captured with is worse than one that fails.
            let registered = FontLoader.registerFontFile(fontFiles[i], defaultFamily)
            if (!registered) {
                let tail = fontFiles[i]
                while (tail.startsWith("../")) {
                    tail = tail.substring(3)
                }
                const roots: string[] = [".", "..", "../..", "../../..", "arktsx", "arktsx/framework"]
                for (let r = 0; r < roots.length && !registered; r++) {
                    registered = FontLoader.registerFontFile(`${roots[r]}/${tail}`, defaultFamily)
                }
            }
            if (!registered) {
                throw new Error(`[HEADLESS TEST ${options.testName}] no font file at ${fontFiles[i]}:`
                    + ` a golden test cannot render with the face it was captured with`)
            }
        }
    }

    RunApplication(app, {
        appTitle: options.appTitle ?? options.testName,
        frameWidth: options.frameWidth ?? 400,
        frameHeight: options.frameHeight ?? 300,
        headless: true,
        maxIterations: options.maxIterations ?? 50,
        fontScale: options.fontScale ?? 1.0,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            console.log(`[HEADLESS TEST ${options.testName}] App initialized`)
            control.setTestMode(true)
            console.log(`[HEADLESS TEST ${options.testName}] Test mode enabled, ${steps.length} steps`)

            const dispatcher = app.getDispatcher()
            const runner = new HeadlessTestRunner(steps, options, output, mode, control, dispatcher)
            dispatcher.setTimeout(() => {
                runner.start()
            }, 100)
        },
        onDeinitApp: () => {
            console.log(`[HEADLESS TEST ${options.testName}] App deinitializing`)
        }
    })
}

/**
 * Returns the aggregated exit code across all headless tests run so far.
 * 0 = all passed, non-zero = at least one failure.
 */
export function getHeadlessTestExitCode(): int {
    return _testExitCode
}
