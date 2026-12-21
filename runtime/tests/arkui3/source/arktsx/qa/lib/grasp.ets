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
 * In-app spec runner over the grasp channel — any live app (including on a
 * device, dialed out via GRASP_PROXY) embeds OnQaSpecServer() and accepts
 * specs through `grasp send_json`:
 *
 *   {kind:"qa_run_spec", spec:{...}}  → {accepted:true, specName} at once;
 *                                       the run starts on this app's own
 *                                       control+dispatcher
 *   {kind:"qa_poll"}                  → {state:"idle"|"running"|"done"|"failed",
 *                                        result?:SpecResult JSON}
 *   {kind:"qa_stop"}                  → {stopped:false, reason:...} (stage 1
 *                                       has no mid-run cancel)
 *
 * Responses must be synchronous (send_json replies with the handler's
 * return value), hence run/poll: the spec drives frames over seconds while
 * each reply is immediate. The same runSpec core as the headless backend.
 */

import { memo } from "arkui.incremental.runtime.annotations"
import { remember } from "arkui.incremental.runtime"
import { AmbientContext, ApplicationContext, OnGrasp } from "arktsx.ui"
import { parseSpec, QaSpec } from "./spec"
import { runSpec, SpecResult } from "./runner"
import { QaSession } from "./session"
import { jsonObj } from "./jsonx-utils"

/** How a started run is launched — injected so the state machine is testable. */
export type QaRunStarter = (spec: QaSpec) => void

/**
 * The qa message endpoint. handleMessage is a pure function of (state,
 * JsonElement) → JsonElement — unit-tested by feeding messages directly,
 * no grasp connection needed.
 */
export class QaSpecServer {
    private readonly starter: QaRunStarter
    private runningSpec: string = ""
    private isRunning: boolean = false
    private lastResult: SpecResult | undefined = undefined
    private crashMessage: string = ""

    constructor(starter: QaRunStarter) {
        this.starter = starter
    }

    /** Dispatch one grasp message; unknown kinds are an error reply, never a throw. */
    handleMessage(data: jsonx.JsonElement): jsonx.JsonElement {
        if (data.jsonType !== jsonx.JsonType.JsonObject) {
            return errorReply("qa message must be a JSON object")
        }
        const kindEl = data.tryGetElement("kind")
        if (kindEl === undefined || kindEl.jsonType !== jsonx.JsonType.JsonString) {
            return errorReply("qa message needs a string 'kind' " +
                "(qa_run_spec | qa_poll | qa_stop)")
        }
        const kind = kindEl.asString()
        if (kind === "qa_run_spec") {
            return this.handleRunSpec(data.tryGetElement("spec"))
        }
        if (kind === "qa_poll") {
            return this.handlePoll()
        }
        if (kind === "qa_stop") {
            return jsonObj((el) => {
                el.setElement("stopped", jsonx.JsonElement.createBoolean(false))
                el.setElement("reason", jsonx.JsonElement.createString(
                    "stage 1 has no mid-run cancel; qa_poll until the current run reports done"))
            })
        }
        return errorReply(`unknown qa message kind '${kind}'`)
    }

    private handleRunSpec(specEl: jsonx.JsonElement | undefined): jsonx.JsonElement {
        if (this.isRunning) {
            return jsonObj((el) => {
                el.setElement("accepted", jsonx.JsonElement.createBoolean(false))
                el.setElement("error", jsonx.JsonElement.createString(
                    `a spec is already running ('${this.runningSpec}'); qa_poll for its result first`))
            })
        }
        if (specEl === undefined || specEl.jsonType !== jsonx.JsonType.JsonObject) {
            return errorReply("qa_run_spec needs a 'spec' object")
        }
        let spec: QaSpec
        try {
            spec = parseSpec(JSON.stringifyJsonElement(specEl), "grasp")
        } catch (e) {
            return errorReply(`spec parse failed: ${e.message}`)
        }
        this.isRunning = true
        this.runningSpec = spec.name
        this.lastResult = undefined
        this.crashMessage = ""
        this.starter(spec)
        return jsonObj((el) => {
            el.setElement("accepted", jsonx.JsonElement.createBoolean(true))
            el.setElement("specName", jsonx.JsonElement.createString(spec.name))
        })
    }

    private handlePoll(): jsonx.JsonElement {
        if (this.isRunning) {
            return jsonObj((el) => {
                el.setElement("state", jsonx.JsonElement.createString("running"))
                el.setElement("specName", jsonx.JsonElement.createString(this.runningSpec))
            })
        }
        if (this.lastResult !== undefined) {
            const result = this.lastResult!
            return jsonObj((el) => {
                el.setElement("state", jsonx.JsonElement.createString(result.passed ? "done" : "failed"))
                el.setElement("specName", jsonx.JsonElement.createString(result.specName))
                el.setElement("result", JSON.parseJsonElement(JSON.stringify(result)))
            })
        }
        if (this.crashMessage.length > 0) {
            const message = this.crashMessage
            return jsonObj((el) => {
                el.setElement("state", jsonx.JsonElement.createString("failed"))
                el.setElement("error", jsonx.JsonElement.createString(message))
            })
        }
        return jsonObj((el) => {
            el.setElement("state", jsonx.JsonElement.createString("idle"))
        })
    }

    /** Called by the starter's completion path — the run finished normally. */
    completeRun(result: SpecResult): void {
        this.lastResult = result
        this.isRunning = false
    }

    /** Called when runSpec itself rejected (a runner crash, not a failed expect). */
    failRun(message: string): void {
        this.crashMessage = message
        this.isRunning = false
    }
}

function errorReply(message: string): jsonx.JsonElement {
    return jsonObj((el) => {
        el.setElement("error", jsonx.JsonElement.createString(message))
    })
}

/**
 * Wire a QaSpecServer to a live app: the starter schedules runSpec on the
 * app's own dispatcher (the same threading as the headless backend — every
 * hop through dispatcher.setTimeout, never blocking the caller).
 */
export function startQaSpecServer(appContext: ApplicationContext): QaSpecServer {
    let serverRef: QaSpecServer | undefined = undefined
    const server = new QaSpecServer((spec: QaSpec): void => {
        const s = serverRef
        if (s === undefined) {
            return
        }
        const control = appContext.getApplicationControl()
        control.setTestMode(true)
        const session = new QaSession(control, appContext.getDispatcher())
        appContext.getDispatcher().setTimeout((): void => {
            runSpec(session, spec)
                .then((result: SpecResult): void => {
                    s.completeRun(result)
                })
                .catch((e): void => {
                    console.error(`[QA GRASP] runSpec crashed: ${e.message}`)
                    s.failRun(e.message)
                })
        }, 100)
    })
    serverRef = server
    return server
}

/**
 * One-line embed for app builders — registers the qa endpoint on the grasp
 * channel with cleanup on unmount (OnGrasp does the rememberDisposable):
 *
 *   Column() {
 *       OnQaSpecServer()
 *       ...app content...
 *   }
 */
@memo
export function OnQaSpecServer(): void {
    // Stateful server — remember() keeps ONE instance across recompositions.
    // Bare instantiation would strand the old server (with its lastResult and
    // running-spec state) while the @memo_skip OnGrasp handler keeps serving
    // the first closure forever: a completed run would then report "idle".
    const context = AmbientContext()
    const server = remember((): QaSpecServer => startQaSpecServer(context))
    OnGrasp((data: jsonx.JsonElement): jsonx.JsonElement | undefined => {
        return server.handleMessage(data)
    })
}
