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

// Shared enums and provider registry — imported by engine, main, prompts, tools, results.
// Extracted to avoid circular dependency: engine ↔ results both need these types.

export enum OutputMode {
    DIRECT_JSON = "direct_json",
    COMPACT_DSL = "compact_dsl",
    MARKDOWN = "markdown"
}

// ─── OutputMode Registry ────────────────────────────────────────────────────
// Single source of truth for every output mode. Adding a mode = one entry here
// + one prompt .txt file. Everything else (labels, ALL_OUTPUT_MODES, engine
// switches, headless arrays) derives from this registry automatically.

export interface ModeDef {
    mode: OutputMode
    label: string            // short UI label ("A2UI", "DSL", "MD")
    promptFile: string       // .txt filename under resources/prompts/
    suffix: string           // appended to the case prompt ("" if none)
    needsStreaming: boolean  // true → stream chunks into A2UIParser; false → plain text
    needsStubConvert: boolean // true → GENERAL suite runs convertGenuiToArkui3 after agent loop
}

// Prompt suffixes — extracted to named constants so MODE_REGISTRY reads cleanly.
const DIRECT_A2UI_SUFFIX: string =
    "\n\n【直接A2UI输出要求】本用例禁止输出紧凑DSL中间表达式；不要输出 root = Column(...)、Text(...)、onClick(...) 这样的语句；请在 [A2UI] 后直接输出合法 components JSON 数组。"
const MARKDOWN_SUFFIX: string =
    "\n\n【Markdown输出要求】本用例禁止输出紧凑DSL和A2UI JSON；不要输出 root = Column(...)、components JSON、ArkTS、HTML 或 CSS；请在 [TEXT] 后输出结构化 Markdown，覆盖核心指标、明细、风险提示和建议动作。"

export const MODE_REGISTRY: ModeDef[] = [
    {
        mode: OutputMode.DIRECT_JSON,
        label: "A2UI",
        promptFile: "agent_direct_a2ui.txt",
        suffix: DIRECT_A2UI_SUFFIX,
        needsStreaming: true,
        needsStubConvert: true,
    },
    {
        mode: OutputMode.COMPACT_DSL,
        label: "DSL",
        promptFile: "agent_with_tools.txt",
        suffix: "",
        needsStreaming: false,
        needsStubConvert: false,
    },
    {
        mode: OutputMode.MARKDOWN,
        label: "MD",
        promptFile: "agent_markdown.txt",
        suffix: MARKDOWN_SUFFIX,
        needsStreaming: false,
        needsStubConvert: false,
    },
]

/** Look up ModeDef by mode enum value. */
export function modeDef(mode: OutputMode): ModeDef {
    // Linear scan — 3 entries, fine. If the registry grows, use a map.
    for (let i: int = 0; i < MODE_REGISTRY.length; i++) {
        if (MODE_REGISTRY[i].mode == mode) { return MODE_REGISTRY[i] }
    }
    return MODE_REGISTRY[0]  // fallback, should never happen
}

// ─── Derived — generated from MODE_REGISTRY, never edited by hand ──────────

/** All modes in display order (for ChoicePicker, headless loops, etc.). */
export const ALL_OUTPUT_MODES: OutputMode[] = [
    OutputMode.DIRECT_JSON,
    OutputMode.COMPACT_DSL,
    OutputMode.MARKDOWN,
]

/** Short UI label for a mode — delegated to the registry. */
export function outputModeLabel(mode: OutputMode): string {
    return modeDef(mode).label
}

export enum LLMProvider {
    DEEPSEEK = "deepseek",
    GLM = "glm",
    DOUBAO = "doubao",
    QWEN_3_5_2b = "qwen3.5-2b",
    QWEN_3_5_4b = "qwen3.5-4b",
    QWEN_3_6 = "qwen3.6-35b-a3b",
}

// ─── Provider Registry ──────────────────────────────────────────────────────
// Single source of truth for all providers. Adding a new provider requires
// ONLY one entry in PROVIDERS — UI, stubReason and buildClient pick it up automatically.

export enum ProviderCategory {
    CLOUD = "cloud",
    LOCAL = "local"
}

export interface ProviderDef {
    key: LLMProvider
    label: string               // display name for UI buttons
    category: ProviderCategory  // group buttons in UI (cloud / local)
    endpointKey: LLMProvider    // key for getLlmEndpointForProvider
    stubReason: string          // "" if working, otherwise why it's a stub
}

export const PROVIDERS: ProviderDef[] = [
    {
        key: LLMProvider.DEEPSEEK,
        label: "DeepSeek",
        category: ProviderCategory.CLOUD,
        endpointKey: LLMProvider.DEEPSEEK,
        stubReason: ""   // working: buildClient creates DeepSeekClient
    },
    {
        key: LLMProvider.GLM,
        label: "GLM",
        category: ProviderCategory.CLOUD,
        endpointKey: LLMProvider.GLM,
        stubReason: ""   // working: buildClient creates GLMClient
    },
    {
        key: LLMProvider.DOUBAO,
        label: "Doubao",
        category: ProviderCategory.CLOUD,
        endpointKey: LLMProvider.DOUBAO,
        stubReason: "Doubao: No API key configured"
    },
    {
        key: LLMProvider.QWEN_3_5_2b,
        label: "Qwen 3.5 2B",
        category: ProviderCategory.LOCAL,
        endpointKey: LLMProvider.QWEN_3_5_2b,
        stubReason: "Qwen 3.5 2B: Ollama not wired yet (arktsx.llm)"
    },
    {
        key: LLMProvider.QWEN_3_5_4b,
        label: "Qwen 3.5 4B",
        category: ProviderCategory.LOCAL,
        endpointKey: LLMProvider.QWEN_3_5_4b,
        stubReason: "Qwen 3.5 4B: Ollama not wired yet (arktsx.llm)"
    },
    {
        key: LLMProvider.QWEN_3_6,
        label: "Qwen 3.6 35B",
        category: ProviderCategory.LOCAL,
        endpointKey: LLMProvider.QWEN_3_6,
        stubReason: "Qwen 3.6 35B: Ollama not wired yet (arktsx.llm)"
    },
]

/** Look up ProviderDef by key (linear scan, fine for 6-element array). */
export function providerDef(key: LLMProvider): ProviderDef | undefined {
    for (let i: int = 0; i < PROVIDERS.length; i++) {
        if (PROVIDERS[i].key == key) { return PROVIDERS[i] }
    }
    return undefined
}

// ─── Provider: derived data (generated from PROVIDERS, never hand-edited) ──

/** All provider keys in PROVIDERS order (for ChoicePicker, etc.). */
export function allProviderKeys(): LLMProvider[] {
    const keys: LLMProvider[] = []
    for (let i: int = 0; i < PROVIDERS.length; i++) {
        keys.push(PROVIDERS[i].key)
    }
    return keys
}

export function providerLabel(key: LLMProvider): string {
    const def: ProviderDef | undefined = providerDef(key)
    return def != undefined ? def.label : ""
}

// ─── Suite Registry ────────────────────────────────────────────────────────

export enum Suite {
    DESKTOP = "desktop",
    GENERAL = "general",
}

export interface SuiteDef {
    suite: Suite
    label: string            // UI display name
    usesAgentLoop: boolean   // true → agent loop (GENERAL); false → direct prompt (DESKTOP)
}

// NOTE: cases arrays (DESKTOP_CASES, GENERAL_CASES) are in cases.ets.
// The SUITE_REGISTRY does NOT own cases — engine.ets maps suite → cases via
// a small helper (see suiteCases() in engine.ets). This avoids a types.ets →
// cases.ets import that would pull BenchCase into the types module.

export const SUITE_REGISTRY: SuiteDef[] = [
    {
        suite: Suite.DESKTOP,
        label: "桌面10",
        usesAgentLoop: false
    },
    {
        suite: Suite.GENERAL,
        label: "通用18",
        usesAgentLoop: true
    }
]

/** Look up SuiteDef by suite enum value. */
export function suiteDef(suite: Suite): SuiteDef {
    for (let i: int = 0; i < SUITE_REGISTRY.length; i++) {
        if (SUITE_REGISTRY[i].suite == suite) { return SUITE_REGISTRY[i] }
    }
    return SUITE_REGISTRY[0]
}

// ─── Derived — generated from SUITE_REGISTRY ───────────────────────────────

export const SUITE_OPTIONS: Suite[] = [Suite.DESKTOP, Suite.GENERAL]

export function suiteLabel(s: Suite): string {
    return suiteDef(s).label
}
