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
import {
    runStreamReceiver,
    runStressDirect,
    runRenderTest,
    runIncrementalRedrawTest,
    runBindingRedrawTest,
    runChatReplay,
    runClickLatencyTest,
    DEFAULT_OPTIONS,
    StressOptions,
    envInt,
    envNumber,
} from "./stress/harness"
import {
    buildSameSurfaceUpdateStream,
    buildSurfaceLifecycleStream,
    StreamScenarioConfig,
} from "./stress/streams"
import {
    CreateSurfaceCommand,
    UpdateSurfaceCommand,
    CreateComponentCommand,
    AttachComponentCommand,
    UpdateDynamicStringValueCommand,
    UpdateDynamicNumberValueCommand,
    UpdateDynamicBooleanValueCommand,
    SurfaceCommand,
    Command,
    TextOptions,
    ColumnOptions,
} from "arktsx.a2ui"

/**
 * CLI entry point for the A2UI headless stress harness.
 *
 * One scenario per process (each run ends with RunApplication's loop exiting the
 * process). Select via STRESS_MODE; drive a batch of scenarios with `npm run
 * stress:all`. Sizes are env-overridable so a leaking path can be amplified until
 * its slope is unambiguous.
 *
 *   STRESS_MODE
 *     stream-same-surface  (default) persistent surface, repeated updateComponents +
 *                           updateDataModel — the realistic streaming-UI leak case.
 *     stream-lifecycle     many createSurface/tree/delete cycles.
 *     direct-tree-rebuild  bypass JSON; drive SurfaceManager with tree-rebuild cmds.
 *     direct-dynamic       bypass JSON; churn dynamic values across types.
 *
 *   STRESS_ITERS, STRESS_TREE_CHILDREN, STRESS_DM_PATHS, STRESS_SURFACES,
 *   STRESS_BATCH, STRESS_SAMPLE_EVERY, STRESS_LEAK_THRESHOLD,
 *   STRESS_WIDTH, STRESS_HEIGHT
 */
/** `STRESS_IMAGE_DIR=/tmp/dir` makes each cycle's tree carry images with fresh urls under it. */
function imagePrefix(): string | undefined {
    const dir = Process.current().getEnv("STRESS_IMAGE_DIR")
    return dir.length > 0 ? (dir.endsWith("/") ? dir : dir + "/") : undefined
}

export function main(): void {
    Libc.initCrashHandlers()
    const mode = Process.current().getEnv("STRESS_MODE")
    const options = makeOptions()

    console.log(`[STRESS] mode=${mode.length > 0 ? mode : "stream-same-surface"} opts=${describeOptions(options)}`)

    if (mode === "stream-lifecycle") {
        const count = envInt("STRESS_SURFACES", 200)
        const children = envInt("STRESS_TREE_CHILDREN", 10)
        runStreamReceiver("stream-lifecycle", buildSurfaceLifecycleStream(count, children), options)
        return
    }

    if (mode === "render-test") {
        runRenderTest("render-test")
        return
    }

    if (mode === "incremental-test") {
        runIncrementalRedrawTest("incr")
        return
    }

    if (mode === "binding-test") {
        runBindingRedrawTest("bind")
        return
    }

    if (mode === "replay-chat") {
        const filePath = Process.current().getEnv("STRESS_CHAT_FILE")
        if (filePath.length === 0) {
            console.error("[STRESS] replay-chat requires STRESS_CHAT_FILE=<path to chat-*.json>")
            return
        }
        runChatReplay(filePath, options)
        return
    }

    if (mode === "latency-test") {
        runClickLatencyTest(envInt("STRESS_CLICKS", 50))
        return
    }

    if (mode === "direct-tree-rebuild") {
        const iters = envInt("STRESS_ITERS", 500)
        const children = envInt("STRESS_TREE_CHILDREN", 20)
        runStressDirect("direct-tree-rebuild", buildDirectTreeRebuildStep("direct", children), iters, options)
        return
    }

    if (mode === "direct-dynamic") {
        const iters = envInt("STRESS_ITERS", 2000)
        const paths = envInt("STRESS_DM_PATHS", 20)
        runStressDirect("direct-dynamic", buildDirectDynamicStep("direct", paths), iters, options)
        return
    }

    // default: stream-same-surface
    const cfg: StreamScenarioConfig = {
        surfaceId: "stress",
        iterations: envInt("STRESS_ITERS", 500),
        treeChildren: envInt("STRESS_TREE_CHILDREN", 20),
        stableIds: Process.current().getEnv("STRESS_STABLE_IDS") == "1",
        imageUrlPrefix: imagePrefix(),
        dataModelPaths: envInt("STRESS_DM_PATHS", 10),
    }
    runStreamReceiver("stream-same-surface", buildSameSurfaceUpdateStream(cfg), options)
}

function makeOptions(): StressOptions {
    const o: StressOptions = {
        frameWidth: envInt("STRESS_WIDTH", DEFAULT_OPTIONS.frameWidth),
        frameHeight: envInt("STRESS_HEIGHT", DEFAULT_OPTIONS.frameHeight),
        batchSize: envInt("STRESS_BATCH", DEFAULT_OPTIONS.batchSize),
        sampleEvery: envInt("STRESS_SAMPLE_EVERY", DEFAULT_OPTIONS.sampleEvery),
        leakThresholdKbPerKIter: envNumber("STRESS_LEAK_THRESHOLD", DEFAULT_OPTIONS.leakThresholdKbPerKIter),
        warmupFraction: DEFAULT_OPTIONS.warmupFraction,
    }
    return o
}

function describeOptions(o: StressOptions): string {
    return `batch=${o.batchSize} sampleEvery=${o.sampleEvery} frame=${o.frameWidth}x${o.frameHeight}` +
        ` leakThreshold=${o.leakThresholdKbPerKIter}KB/1k-batch`
}

/**
 * Direct tree-rebuild: iter 0 creates the surface + a root Column with `children`
 * Text nodes; every later iter recreates that tree on the same surface. Exercises
 * `SurfaceState.createComponent()` overwriting existing ids without disposal — the
 * prime leak suspect on the UI update path (state.ets:322).
 */
function buildDirectTreeRebuildStep(surfaceId: string, children: int): (iteration: int) => SurfaceCommand[] {
    return (iteration: int): SurfaceCommand[] => {
        const out: SurfaceCommand[] = []
        if (iteration === 0) {
            out.push(new CreateSurfaceCommand(surfaceId, "stress"))
        }
        const inner: Command[] = []
        for (let i = 0; i < children; i++) {
            const id = "t" + i.toString()
            inner.push(new CreateComponentCommand("Text", new TextOptions(id, "iter-" + iteration.toString() + "-" + i.toString())))
        }
        inner.push(new CreateComponentCommand("Column", new ColumnOptions("root")))
        for (let i = 0; i < children; i++) {
            inner.push(new AttachComponentCommand("t" + i.toString(), "root"))
        }
        out.push(new UpdateSurfaceCommand(surfaceId, inner))
        return out
    }
}

/**
 * Direct dynamic churn: a persistent surface with a single Text; each iter flips
 * `paths` dynamic values across string/number/boolean. Exercises
 * `setDynamic*Value` -> `disposeAndDeleteState` on the other typed maps.
 */
function buildDirectDynamicStep(surfaceId: string, paths: int): (iteration: int) => SurfaceCommand[] {
    return (iteration: int): SurfaceCommand[] => {
        const out: SurfaceCommand[] = []
        if (iteration === 0) {
            out.push(new CreateSurfaceCommand(surfaceId, "stress"))
            const setup: Command[] = [
                new CreateComponentCommand("Text", new TextOptions("t0", "counter")),
                new CreateComponentCommand("Column", new ColumnOptions("root")),
                new AttachComponentCommand("t0", "root"),
            ]
            out.push(new UpdateSurfaceCommand(surfaceId, setup))
        }
        const cmds: Command[] = []
        for (let p = 0; p < paths; p++) {
            const path = "/v" + p.toString()
            const mod = (iteration + p) % 3
            if (mod === 0) {
                cmds.push(new UpdateDynamicStringValueCommand(path, "s-" + iteration.toString()))
            } else if (mod === 1) {
                cmds.push(new UpdateDynamicNumberValueCommand(path, iteration * 10 + p))
            } else {
                cmds.push(new UpdateDynamicBooleanValueCommand(path, ((iteration + p) % 2) === 0))
            }
        }
        out.push(new UpdateSurfaceCommand(surfaceId, cmds))
        return out
    }
}
