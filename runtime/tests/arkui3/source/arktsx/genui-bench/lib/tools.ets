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

// Stub tools + agent loop for benchmarking general-18 cases.
//
// Design: the benchmark measures LLM behavior (tool SELECTION via [TOOL_CALL] markers + UI generation),
// NOT tool execution. So tools return deterministic canned data (reproducible). Real tool implementations
// live elsewhere (smarty plugins in the server; genui tools in its repo). This file is benchmark-only.
//
// The agent loop: multi-round [TOOL_CALL] -> stub -> [TOOL_RESULT] -> repeat -> final [A2UI]/[TEXT].
// Uses the genui system prompts (agent_with_tools/agent_direct_a2ui/agent_markdown — all have the tool catalog).
import { LLMClient } from "arktsx.llm"
import { buildPrompt } from "./prompts"
import { OutputMode } from "./types"

const MAX_ROUNDS: int = 4

// Expected tool per case id — for the tool-accuracy metric (did the model call the RIGHT tool?).
export function expectedToolFor(caseId: string): string {
    if (caseId == "weather_forecast_card") { return "weather_query" }
    if (caseId == "calendar_meeting_plan") { return "calendar_query" }
    if (caseId == "order_delivery_tracking") { return "food_search" }
    if (caseId == "local_restaurant_recommend") { return "food_search" }
    if (caseId == "news_hot_topic_brief") { return "web_search" }
    return "none"
}

// Stub executor: returns plausible canned JSON per tool name (deterministic -> reproducible benchmarks).
export function executeStub(toolName: string): string {
    if (toolName == "weather_query") {
        return "{\"city\":\"上海\",\"temperature\":21,\"weather\":\"晴\",\"humidity\":55,\"wind\":\"东南风3级\",\"aqi\":82,\"feels_like\":23,\"high\":25,\"low\":18}"
    }
    if (toolName == "calendar_query") {
        return "{\"date\":\"2026-06-24\",\"events\":[{\"title\":\"团队周会\",\"time\":\"09:00-10:00\",\"location\":\"会议室A\"},{\"title\":\"产品评审\",\"time\":\"14:00-15:30\",\"location\":\"会议室B\"}],\"totalCount\":2}"
    }
    if (toolName == "food_search") {
        return "{\"restaurants\":[{\"name\":\"川味轩\",\"cuisine\":\"川菜\",\"rating\":4.5,\"avgPrice\":45},{\"name\":\"粤菜馆\",\"cuisine\":\"粤菜\",\"rating\":4.7,\"avgPrice\":60}],\"totalCount\":2}"
    }
    if (toolName == "web_search") {
        return "{\"query\":\"生成式UI\",\"sources\":5,\"summary\":\"生成式UI通过LLM驱动动态界面生成，正在改变移动应用交互方式\",\"results\":[{\"title\":\"Generative UI: The Future of Mobile\",\"url\":\"example.com/1\"}]}"
    }
    if (toolName == "entertainment_recommend") {
        return "{\"recommendations\":[{\"title\":\"流浪地球3\",\"type\":\"movie\",\"rating\":8.8,\"year\":2026}],\"totalCount\":1}"
    }
    if (toolName == "gallery_search") {
        return "{\"photos\":[{\"title\":\"黄山日出\",\"date\":\"2026-06-20\"}],\"totalCount\":1}"
    }
    if (toolName == "alarm_set") {
        return "{\"status\":\"created\",\"alarm\":{\"time\":\"07:30\",\"label\":\"起床\",\"repeat\":\"weekdays\"}}"
    }
    return "{\"error\":\"unknown tool: " + toolName + "\"}"
}

// Parse the tool name from a [TOOL_CALL] marker in the model's response. Returns "" if no [TOOL_CALL].
export function parseToolCallName(resp: string): string {
    const marker: string = "[TOOL_CALL]"
    const idx: int = resp.indexOf(marker)
    if (idx < 0) {
        return ""
    }
    const after: string = resp.substring(idx + marker.length)
    const key: string = "\"name\":"
    const keyIdx: int = after.indexOf(key)
    if (keyIdx < 0) {
        return ""
    }
    const q1: int = after.indexOf("\"", keyIdx + key.length)
    if (q1 < 0) {
        return ""
    }
    const q2: int = after.indexOf("\"", q1 + 1)
    if (q2 < 0) {
        return ""
    }
    return after.substring(q1 + 1, q2)
}

// Agent loop result — returned by runAgentLoop, consumed by the caller for metrics.
export class AgentLoopResult {
    resp: string = ""
    llmCallCount: int = 0
    toolCallCount: int = 0
    toolNames: string = ""
    toolResults: string = ""
}

// Agent loop: multi-round [TOOL_CALL] -> stub -> [TOOL_RESULT] -> repeat -> final [A2UI]/[TEXT].
// The model drives the loop: it decides which tools to call (if any) and when to emit the final UI.
export async function runAgentLoop(
    llm: LLMClient,
    mode: OutputMode,
    casePrompt: string
): Promise<AgentLoopResult> {
    const result: AgentLoopResult = new AgentLoopResult()
    let prompt: string = buildPrompt(mode, casePrompt)
    for (let round: int = 0; round < MAX_ROUNDS; round++) {
        result.llmCallCount = result.llmCallCount + 1
        result.resp = await llm.sendMessage(prompt, false)
        const toolName: string = parseToolCallName(result.resp)
        if (toolName.length == 0) {
            break
        }
        result.toolCallCount = result.toolCallCount + 1
        result.toolNames = result.toolNames + (result.toolNames.length > 0 ? "," : "") + toolName
        const stubResult: string = executeStub(toolName)
        result.toolResults = result.toolResults + (result.toolResults.length > 0 ? "\n" : "") + "[TOOL_RESULT]\n" + stubResult
        prompt = prompt + "\n\n[TOOL_RESULT]\n" + stubResult
    }
    return result
}
