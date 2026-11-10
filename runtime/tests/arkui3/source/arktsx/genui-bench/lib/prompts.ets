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

import { readFileSync } from "arktsx.io"
import { promptDir } from "./config"
import { OutputMode, ModeDef, modeDef } from "./types"

// Faithful genui prompts — ported verbatim from
// genui_evaluation/entry/src/main/resources/rawfile/prompts/.
// Prompt file + suffix per mode are defined in MODE_REGISTRY (types.ets).
// This file is now a thin wrapper: read file + concatenate.

const PROMPT_DIR: string = promptDir()

function systemPromptFor(mode: OutputMode): string {
    return readFileSync(PROMPT_DIR + "/" + modeDef(mode).promptFile)
}

// Build the prompt per mode: system prompt + case + suffix.
// All mode-specific data (file, suffix) comes from MODE_REGISTRY.
export function buildPrompt(mode: OutputMode, casePrompt: string): string {
    const def: ModeDef = modeDef(mode)
    return systemPromptFor(mode) + "\n\n" + casePrompt + def.suffix
}
