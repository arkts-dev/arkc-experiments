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
 * In-app aesthetics endpoint over the grasp channel — the assess_aesthetics
 * MCP tool's device side, mirroring qa's OnQaSpecServer. assess starts the
 * cascade on the app dispatcher and replies immediately; poll returns the
 * report once done.
 */

import { memo } from "arkui.incremental.runtime.annotations"
import { remember } from "arkui.incremental.runtime"
import { AmbientContext, ApplicationContext, OnGrasp } from "arktsx.ui"
import { Base64, DirectBuffer, Process } from "arktsx.io"
import {
    AestheticProfileId,
    AestheticsCascade,
    CascadeConfig,
    CascadeInput,
    JudgementReport,
    MeasuredBox,
    PixelFrame,
    aestheticProfileToString,
    judgementToJSON,
    parseAestheticProfile,
    repairPrompt
} from "./index"
import { AestheticsWalker } from "./walker"
import { pixelFrameFromPng } from "./pixel-frame"

/** What one assessment run was asked to do. */
export class AssessRequest {
    readonly profile: AestheticProfileId
    readonly runL0: boolean
    readonly runL1: boolean
    readonly runL2: boolean
    readonly runL3: boolean
    readonly intent: string

    constructor(
        profile: AestheticProfileId,
        runL0: boolean,
        runL1: boolean,
        runL2: boolean,
        runL3: boolean,
        intent: string
    ) {
        this.profile = profile
        this.runL0 = runL0
        this.runL1 = runL1
        this.runL2 = runL2
        this.runL3 = runL3
        this.intent = intent
    }
}

/** How a started assessment is launched — injected so the state machine is testable. */
export type AssessStarter = (request: AssessRequest) => void

/**
 * The aesthetics message endpoint. handleMessage is a pure function of
 * (state, JsonElement) → JsonElement — unit-tested by feeding messages
 * directly, no grasp connection needed.
 */
export class AestheticsGraspServer {
    private readonly starter: AssessStarter
    private isRunning: boolean = false
    private lastReport: JudgementReport | undefined = undefined
    private lastReportJSON: string | undefined = undefined
    private lastRepairPrompt: string | undefined = undefined
    private crashMessage: string = ""

    constructor(starter: AssessStarter) {
        this.starter = starter
    }

    /** Dispatch one grasp message; unknown kinds are an error reply, never a throw. */
    handleMessage(data: jsonx.JsonElement): jsonx.JsonElement {
        if (data.jsonType !== jsonx.JsonType.JsonObject) {
            return errorReply("aesthetics message must be a JSON object")
        }
        const kindEl = data.tryGetElement("kind")
        if (kindEl === undefined || kindEl.jsonType !== jsonx.JsonType.JsonString) {
            return errorReply("aesthetics message needs a string 'kind' " +
                "(aesthetics_assess | aesthetics_poll)")
        }
        const kind = kindEl.asString()
        if (kind === "aesthetics_assess") {
            return this.handleAssess(data)
        }
        if (kind === "aesthetics_poll") {
            return this.handlePoll()
        }
        return errorReply(`unknown aesthetics message kind '${kind}'`)
    }

    private handleAssess(data: jsonx.JsonElement): jsonx.JsonElement {
        if (this.isRunning) {
            return jsonObj((el) => {
                el.setElement("accepted", jsonx.JsonElement.createBoolean(false))
                el.setElement("error", jsonx.JsonElement.createString(
                    "an assessment is already running; aesthetics_poll for its result first"))
            })
        }
        let profile = AestheticProfileId.US
        const profileEl = data.tryGetElement("profile")
        if (profileEl !== undefined && profileEl.jsonType === jsonx.JsonType.JsonString) {
            try {
                profile = parseAestheticProfile(profileEl.asString())
            } catch (unknownProfile) {
                return errorReply(`unknown profile '${profileEl.asString()}' (us|eu|cn|jp)`)
            }
        }
        let runL0 = true
        let runL1 = true
        let runL2 = true
        let runL3 = true
        const layersEl = data.tryGetElement("layers")
        if (layersEl !== undefined && layersEl.jsonType === jsonx.JsonType.JsonObject) {
            runL0 = layerFlag(layersEl, "l0", runL0)
            runL1 = layerFlag(layersEl, "l1", runL1)
            runL2 = layerFlag(layersEl, "l2", runL2)
            runL3 = layerFlag(layersEl, "l3", runL3)
        }
        let intent = ""
        const intentEl = data.tryGetElement("intent")
        if (intentEl !== undefined && intentEl.jsonType === jsonx.JsonType.JsonString) {
            intent = intentEl.asString()
        }
        this.isRunning = true
        this.lastReport = undefined
        this.lastReportJSON = undefined
        this.lastRepairPrompt = undefined
        this.crashMessage = ""
        this.starter(new AssessRequest(profile, runL0, runL1, runL2, runL3, intent))
        return jsonObj((el) => {
            el.setElement("accepted", jsonx.JsonElement.createBoolean(true))
            el.setElement("profile", jsonx.JsonElement.createString(aestheticProfileToString(profile)))
        })
    }

    private handlePoll(): jsonx.JsonElement {
        if (this.isRunning) {
            return jsonObj((el) => {
                el.setElement("state", jsonx.JsonElement.createString("running"))
            })
        }
        const report = this.lastReport
        if (report !== undefined) {
            const reportJSON = this.lastReportJSON ?? judgementToJSON(report)
            const prompt = this.lastRepairPrompt ?? repairPrompt(report)
            return jsonObj((el) => {
                el.setElement("state", jsonx.JsonElement.createString("done"))
                el.setElement("report", JSON.parseJsonElement(reportJSON))
                el.setElement("repairPrompt", jsonx.JsonElement.createString(prompt))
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

    /** Called by the starter's completion path — the cascade finished normally. */
    completeRun(report: JudgementReport): void {
        this.lastReport = report
        this.lastReportJSON = judgementToJSON(report)
        this.lastRepairPrompt = repairPrompt(report)
        this.isRunning = false
    }

    /** Called when capture or the cascade itself rejected. */
    failRun(message: string): void {
        this.crashMessage = message
        this.isRunning = false
    }
}

function layerFlag(layersEl: jsonx.JsonElement, name: string, fallback: boolean): boolean {
    const flagEl = layersEl.tryGetElement(name)
    if (flagEl === undefined) {
        return fallback
    }
    const isTrue = flagEl.jsonType === jsonx.JsonType.JsonTrue
    const isFalse = flagEl.jsonType === jsonx.JsonType.JsonFalse
    if (!isTrue && !isFalse) {
        return fallback
    }
    return isTrue
}

function jsonObj(build: (el: jsonx.JsonElement) => void): jsonx.JsonElement {
    const el = new jsonx.JsonElement()
    build(el)
    return el
}

function errorReply(message: string): jsonx.JsonElement {
    return jsonObj((el) => {
        el.setElement("error", jsonx.JsonElement.createString(message))
    })
}

/**
 * Wire an AestheticsGraspServer to a live app: the starter captures the
 * settled frame (PNG for L1, JPEG for L3) and walks the component tree (L0)
 * on the app's own dispatcher, then runs the cascade. FrameData holds the
 * live picture — dispose strictly after both encodes. The judge's HTTP goes
 * through the app context's shared client (getHttpClient) — never a private
 * one — so L3 rides the app's connection lifecycle.
 */
export function startAestheticsServer(appContext: ApplicationContext): AestheticsGraspServer {
    let serverRef: AestheticsGraspServer | undefined = undefined
    const server = new AestheticsGraspServer((request: AssessRequest): void => {
        const s = serverRef
        if (s === undefined) {
            return
        }
        appContext.getDispatcher().setTimeout((): void => {
            runAssessment(appContext, request)
                .then((report: JudgementReport): void => {
                    s.completeRun(report)
                })
                .catch((e): void => {
                    console.error(`[AESTHETICS GRASP] assessment crashed: ${e.message}`)
                    s.failRun(e.message)
                })
        }, 100)
    })
    serverRef = server
    return server
}

async function runAssessment(
    appContext: ApplicationContext,
    request: AssessRequest
): Promise<JudgementReport> {
    const control = appContext.getApplicationControl()
    const input = new CascadeInput("grasp-screen")
    input.intent = request.intent

    const root = control.getRootComponentNode()
    if (root !== undefined) {
        const boxes: MeasuredBox[] = AestheticsWalker.collect(root)
        if (boxes.length > 0) {
            input.boxes = boxes
            input.screenW = screenExtentX(boxes)
            input.screenH = screenExtentY(boxes)
            const ids: string[] = []
            for (let i = 0; i < boxes.length; i++) {
                if (boxes[i].id.length > 0 && ids.indexOf(boxes[i].id) < 0) {
                    ids.push(boxes[i].id)
                }
            }
            input.componentIds = ids
        }
    }

    let jpegBase64: string | undefined = undefined
    const frameData = await control.getFrameData()
    if (frameData !== undefined) {
        try {
            if (request.runL1 || request.runL2) {
                const png = frameData.toPNG()
                const pixelFrame = pixelFrameFromPng(png)
                png.close()
                if (pixelFrame !== undefined) {
                    input.frame = pixelFrame
                    if (input.screenW <= 0.0) {
                        input.screenW = pixelFrame.width.toDouble()
                    }
                    if (input.screenH <= 0.0) {
                        input.screenH = pixelFrame.height.toDouble()
                    }
                }
            }
            if (request.runL3) {
                const jpeg = frameData.toJPEG(80)
                jpegBase64 = Base64.encodeBuffer(jpeg)
                jpeg.close()
            }
        } finally {
            frameData.dispose()
        }
    }
    if (input.screenW <= 0.0) {
        input.screenW = 1.0
    }
    if (input.screenH <= 0.0) {
        input.screenH = 1.0
    }

    const config = new CascadeConfig()
    config.profile = request.profile
    config.ignoreGates = Process.current().getEnv("AESTHETICS_IGNORE_GATES") === "1"
    config.runL0 = request.runL0
    config.runL1 = request.runL1
    config.runL2 = request.runL2
    config.runL3 = request.runL3
    const env = Process.current()
    config.l2ParamPath = env.getEnv("AESTHETICS_L2_PARAM")
    config.l2BinPath = env.getEnv("AESTHETICS_L2_BIN")
    config.l2EnsembleDir = env.getEnv("AESTHETICS_L2_DIR")
    config.yoloParamPath = env.getEnv("AESTHETICS_YOLO_PARAM")
    config.yoloBinPath = env.getEnv("AESTHETICS_YOLO_BIN")

    const cascade = new AestheticsCascade(appContext.getHttpClient(), config)
    try {
        return await cascade.assess(input)
    } finally {
        // PixelFrame buffers are caller-owned and die with the input; the
        // HTTP client belongs to the app context and outlives this call.
        cascade.dispose()
        const frame = input.frame
        if (frame !== undefined) {
            frame.rgba.close()
        }
    }
}

function screenExtentX(boxes: MeasuredBox[]): double {
    let max: double = 0.0
    for (let i = 0; i < boxes.length; i++) {
        if (boxes[i].visible && boxes[i].right() > max) {
            max = boxes[i].right()
        }
    }
    return max
}

function screenExtentY(boxes: MeasuredBox[]): double {
    let max: double = 0.0
    for (let i = 0; i < boxes.length; i++) {
        if (boxes[i].visible && boxes[i].bottom() > max) {
            max = boxes[i].bottom()
        }
    }
    return max
}

/**
 * One-line embed for app builders — registers the aesthetics endpoint on the
 * grasp channel with cleanup on unmount (OnGrasp does the rememberDisposable):
 *
 *   Column() {
 *       OnAestheticsServer()
 *       ...app content...
 *   }
 *
 * The judge's HTTP rides the app context's shared client; L3 needs a vision
 * model configured in the environment, otherwise the cascade skips it.
 */
@memo
export function OnAestheticsServer(): void {
    // Stateful server — remember() keeps ONE instance across recompositions
    // (same reasoning as qa's OnQaSpecServer).
    const context = AmbientContext()
    const server = remember((): AestheticsGraspServer => startAestheticsServer(context))
    OnGrasp((data: jsonx.JsonElement): jsonx.JsonElement | undefined => {
        return server.handleMessage(data)
    })
}
