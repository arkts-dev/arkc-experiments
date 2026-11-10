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

// Per-case metrics — the single object that flows through runCase → runCaseWithRender →
// runAgentLoop → runAllCases → BenchLogger. Adding a new metric requires only:
//   1. a field here (+ default value),
//   2. one column in CSV_HEADER (results.ets),
//   3. one line in BenchLogger.saveCaseResult().
export class CaseMetrics {
    // --- filled by runCase / runCaseWithRender ---
    resp: string = ""
    t0: number = 0
    firstTokenMs: number = 0
    promptTokensApprox: int = 0

    // --- filled by agent loop ---
    llmCallCount: int = 0
    toolCallCount: int = 0
    toolNamesStr: string = ""

    // --- new fields (stub-filled for now, wired later) ---
    // TODO: thinkingDetected/thinkingChunks — set when model emits thinking/reasoning_content.
    // TODO: danglingRefs/selfRefs — count during A2UI JSON parsing (children → nonexistent id / self-reference).
    thinkingDetected: boolean = false
    thinkingChunks: int = 0
    danglingRefs: int = 0
    selfRefs: int = 0
    completionTokensApprox: int = 0
    firstUiElementMs: number = 0
    totalTokensApprox: int = 0
    chunkCount: int = 0
    contentDeltaCount: int = 0
    intermediateExpressionChars: int = 0
    a2uiJsonChars: int = 0
    skipLines: int = 0

    // --- filled by caller ---
    errText: string = ""
    round: number = 1
}
