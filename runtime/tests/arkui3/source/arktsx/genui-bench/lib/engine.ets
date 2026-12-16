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

import {
    SurfaceManager,
    A2UIParser,
    StreamProcessor,
    systemPrompt as a2uiSystemPrompt
} from "arktsx.a2ui"
import {
    HttpClient
} from "arktsx.http-client"
import {
    DeepSeekClient,
    DeepseekOptions,
    GLMClient,
    GLMOptions,
    LLMClient,
    getLlmEndpointForProvider
} from "arktsx.llm"
import {
    OutputMode,
    LLMProvider,
    Suite,
    ProviderDef,
    PROVIDERS,
    providerDef,
    modeDef,
    suiteDef,
} from "./types"
import {
    DESKTOP_CASES,
    GENERAL_CASES,
    BenchCase
} from "./cases"
import {
    buildPrompt
} from "./prompts"
import { BenchLogger } from "./results"
import { CaseMetrics } from "./metrics"
import {
    runAgentLoop,
    AgentLoopResult
} from "./tools"
import {
    readDeepseekKey,
    readGlmKey
} from "./config"
import {
    convertGenuiToArkui3
} from "./converter"

function stubReason(providerKey: LLMProvider): string {
    const def: ProviderDef | undefined = providerDef(providerKey)
    if (def != undefined && def.stubReason.length > 0) {
        return def.stubReason
    }
    return `unknown provider: ${providerKey}`
}

// arkui3 A2UI system prompt with the surfaceId substituted + the user request appended.
// The model then emits v0.9 envelopes (createSurface/updateComponents) in arkui3's own schema,
// which the native A2UIParser renders directly — same approach as chat/prompt-builder.ets.
function buildArkui3Prompt(
    surfaceId: string,
    userMessage: string
): string {
    return a2uiSystemPrompt.replace(new RegExp("{surfaceId}", "g"), surfaceId) + "User request:" + userMessage
}

// Provider client factory. Working providers: DeepSeek, GLM.
// Stub providers (Doubao, Qwen*) return undefined → runAllCases shows stubReason.
// Uses PROVIDERS registry for stub detection; actual construction is per-provider.
function buildClient(providerKey: LLMProvider): LLMClient | undefined {
    // Check registry first — if stub, don't attempt client construction.
    const def: ProviderDef | undefined = providerDef(providerKey)
    if (def != undefined && def.stubReason.length > 0) {
        return undefined
    }
    const http: HttpClient = new HttpClient()
    switch (providerKey) {
        case LLMProvider.DEEPSEEK: {
            const opts = new DeepseekOptions(
                readDeepseekKey(),
                getLlmEndpointForProvider(def!.endpointKey)
            )
            opts.timeout = 180000   // 3 min per case — enough for benchmark responses
            opts.connectTimeout = 10000
            return new DeepSeekClient(http, opts)
        }
        case LLMProvider.GLM: {
            const opts = new GLMOptions(
                readGlmKey(),
                getLlmEndpointForProvider(def!.endpointKey)
            )
            opts.timeout = 180000   // 3 min per case — enough for benchmark responses
            opts.connectTimeout = 10000
            return new GLMClient(http, opts)
        }
        // TODO: Doubao — add DoubaoClient + readDoubaoKey
        // TODO: Qwen*/Ollama — add OllamaClient (direct HTTP, not arktsx.llm)
        default:
            return undefined
    }
}

// MUTATION pattern — caller creates CaseMetrics, runCase fills the LLM-call fields.
// Matches the arkui3 harness style (inject mutable output object). Returns the same
// object for chaining convenience.
/** Check if accumulated response contains the first recognisable UI element. */
function hasUiMarker(acc: string): boolean {
    // JSONL arkui3: createSurface or component type.
    if (acc.indexOf("createSurface") >= 0) { return true }
    if (acc.indexOf("\"component\":") >= 0) { return true }
    // Compact DSL: component declaration or event.
    if (acc.indexOf("= Column(") >= 0 || acc.indexOf("= Row(") >= 0) { return true }
    if (acc.indexOf("= Text(") >= 0 || acc.indexOf("= Button(") >= 0) { return true }
    if (acc.indexOf("onClick(") >= 0) { return true }
    // Markdown text mode: [TEXT] marker.
    if (acc.indexOf("[TEXT]") >= 0) { return true }
    return false
}

async function runCase(
    llm: LLMClient,
    prompt: string,
    outMetrics: CaseMetrics,
    onProgress?: (content: string) => void
): Promise<CaseMetrics> {
    outMetrics.t0 = Date.now().toDouble()
    outMetrics.promptTokensApprox = prompt.length / 2
    let ftTime: long = 0
    let uiTime: long = 0
    let accResp: string = ""
    let chunks: int = 0
    let deltas: int = 0
    outMetrics.resp = await llm.sendMessage(prompt, true, (content: string): void => {
        if (ftTime == 0) { ftTime = Date.now() }
        chunks = chunks + 1
        if (content.length > 0) { deltas = deltas + 1 }
        accResp = accResp + content
        if (uiTime == 0 && hasUiMarker(accResp)) { uiTime = Date.now() }
        // Heartbeat: log every 100 chunks so we can tell LLM is alive.
        if (chunks % 100 == 0) {
            const elapsed: number = Date.now().toDouble() - outMetrics.t0
            console.log("[bench] streaming chunk " + chunks.toString() + " elapsed=" + elapsed.toString() + "ms chars=" + accResp.length.toString())
        }
        if (onProgress != undefined) { onProgress(content) }
    })
    outMetrics.firstTokenMs = ftTime > 0 ? ftTime.toDouble() - outMetrics.t0 : 0
    outMetrics.firstUiElementMs = uiTime > 0 ? uiTime.toDouble() - outMetrics.t0 : 0
    outMetrics.chunkCount = chunks
    outMetrics.contentDeltaCount = deltas
    // Token estimates (same heuristic as promptTokensApprox — chars / 2).
    outMetrics.completionTokensApprox = outMetrics.resp.length / 2
    outMetrics.totalTokensApprox = outMetrics.promptTokensApprox + outMetrics.completionTokensApprox
    return outMetrics
}

async function runCaseWithRender(
    llm: LLMClient,
    prompt: string,
    surfaceManager: SurfaceManager,
    outMetrics: CaseMetrics
): Promise<CaseMetrics> {
    const parser: A2UIParser = new A2UIParser()
    parser.customComponents = surfaceManager.customComponents
    const stream: StreamProcessor = new StreamProcessor(surfaceManager, parser)
    await runCase(llm, prompt, outMetrics, (content: string): void => {
        stream.processChunk(content)
    })
    stream.finalize()
    return outMetrics
}

// Run all cases for the selected provider/mode/suite.
export async function runAllCases(
    providerKey: LLMProvider,
    mode: OutputMode,
    suite: Suite,
    surfaceManager: SurfaceManager,
    onCaseStart?: (caseId: string) => void,
    onProgress?: (msg: string) => void,
    onCaseEnd?: () => Promise<void>,
    onResp?: (caseId: string, resp: string) => void,
    rounds?: int
): Promise<string> {
    const totalRounds: int = rounds != undefined ? rounds : 3
    const llm: LLMClient | undefined = buildClient(providerKey)
    if (llm == undefined) {
        return "stub: " + providerKey + " — " + stubReason(providerKey)
    }

    const cases: BenchCase[] = suiteDef(suite).usesAgentLoop ? GENERAL_CASES : DESKTOP_CASES
    const total: int = cases.length
    const logger: BenchLogger = new BenchLogger(suite, mode, providerKey)
    const runRows: int = total * totalRounds
    console.log("[bench] RUN START provider=" + providerKey + " mode=" + mode + " rounds=" + totalRounds.toString() + " dir=" + logger.outDir)
    for (let round: int = 1; round <= totalRounds; round++) {
        for (let i: int = 0; i < total; i++) {
            const curBenchCase: BenchCase = cases[i]
            onCaseStart?.("R" + round.toString() + " " + curBenchCase.id)
            console.log("[bench] R" + round.toString() + "/" + totalRounds.toString() + " case " + (i + 1).toString() + "/" + total.toString() + " START " + curBenchCase.id)
            onProgress?.("R" + round.toString() + " case " + (i + 1).toString() + "/" + total.toString() + " (" + mode + "): " + curBenchCase.id + " — calling...")
            const caseMetrics: CaseMetrics = new CaseMetrics()
            caseMetrics.round = round
            try {
                if (suiteDef(suite).usesAgentLoop) {
                    // ─── Agent loop (GENERAL suite) + optional stub render ───
                    caseMetrics.t0 = Date.now().toDouble()
                    caseMetrics.promptTokensApprox = (buildPrompt(mode, curBenchCase.prompt)).length / 2
                    const loopResult: AgentLoopResult = await runAgentLoop(llm, mode, curBenchCase.prompt)
                    caseMetrics.resp = loopResult.resp
                    caseMetrics.llmCallCount = loopResult.llmCallCount
                    caseMetrics.toolCallCount = loopResult.toolCallCount
                    caseMetrics.toolNamesStr = loopResult.toolNames
                    caseMetrics.completionTokensApprox = loopResult.resp.length / 2
                    caseMetrics.totalTokensApprox = caseMetrics.promptTokensApprox + caseMetrics.completionTokensApprox
                    console.log("[bench] agent loop: rounds=" + caseMetrics.llmCallCount.toString() + " tools=" + caseMetrics.toolCallCount.toString() + " names=" + caseMetrics.toolNamesStr + " respLen=" + loopResult.resp.length.toString())
                    if (modeDef(mode).needsStubConvert) {
                        const targetSid: string = "card-" + round.toString() + "-" + i.toString()
                        const envelopes: string[] = convertGenuiToArkui3(loopResult.resp, targetSid)
                        if (envelopes.length > 0) {
                            let allLines: string = ""
                            for (let j: int = 0; j < envelopes.length; j++) {
                                allLines = allLines + envelopes[j] + "\n"
                            }
                            const parser: A2UIParser = new A2UIParser()
                            parser.customComponents = surfaceManager.customComponents
                            const stream: StreamProcessor = new StreamProcessor(surfaceManager, parser)
                            stream.processChunk(allLines)
                            stream.finalize()
                            console.log("[bench] stubbed surface=" + targetSid)
                        }
                    }
                } else {
                    // ─── Direct prompt (DESKTOP suite) ───
                    if (modeDef(mode).needsStreaming) {
                        const targetSid: string = "card-" + round.toString() + "-" + i.toString()
                        const casePrompt: string = curBenchCase.prompt.replaceAll("desktop_card", targetSid)
                        const promptStr: string = buildArkui3Prompt(targetSid, casePrompt)
                        await runCaseWithRender(llm, promptStr, surfaceManager, caseMetrics)
                        console.log("[bench] streaming-rendered surface=" + targetSid + " chars=" + caseMetrics.resp.length.toString())
                    } else {
                        await runCase(llm, buildPrompt(mode, curBenchCase.prompt), caseMetrics)
                    }
                }
                onResp?.(curBenchCase.id, caseMetrics.resp)
                onProgress?.("R" + round.toString() + " case " + (i + 1).toString() + "/" + total.toString() + " ok (" + caseMetrics.resp.length.toString() + " chars)")
            } catch (e) {
                caseMetrics.errText = e.message
                onProgress?.("R" + round.toString() + " case " + (i + 1).toString() + "/" + total.toString() + " error: " + caseMetrics.errText)
                console.log("[bench] case " + curBenchCase.id + " ERROR " + caseMetrics.errText)
            }
            logger.saveCaseResult(curBenchCase, caseMetrics)
            if (onCaseEnd != undefined) {
                await onCaseEnd()
            }
        }
    }
    console.log("[bench] RUN END rounds=" + totalRounds.toString() + " rows=" + runRows.toString() + " dir=" + logger.outDir)
    return "done: " + runRows.toString() + " rows (" + totalRounds.toString() + " rounds " + total.toString() + " cases) -> " + logger.outDir
}