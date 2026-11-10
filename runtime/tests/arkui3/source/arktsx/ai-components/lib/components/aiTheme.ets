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

import { memo } from "arkui.incremental.runtime.annotations"
import { remember, memoize, scheduleCallback } from "arkui.incremental.runtime"
import {
    Row,
    Alignment,
    AmbientTheme,
    Text,
    VBox,
    SizePolicy,
    withTheme,
    Theme,
    ThemeDescription,
    Colors,
    Color,
} from "arktsx.ui"
import { ambientAIController } from "../controller"
import { AIGenerationPhase, AIGenerationState, formatElapsedMs } from "../generation"
import { AiCopyButton } from "./aiCopyButton"
import { AISpinner } from "./aiSpinner"

/**
 * Generates a color theme for the prompt and renders its children under it.
 * The LLM returns a compact JSON palette (hex colors); the component parses it
 * into a [Theme] and applies it with [withTheme], so the wrapped content is
 * styled to the topic's mood.
 */
@memo
export function AITheme(prompt: string, @memo content: () => void): void {
    const controller = ambientAIController()
    const state = remember(() => new AIGenerationState())
    const theme = memoize((): Theme => themeFromJson(state.content.value))

    VBox({
        direction: "vertical",
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        onAppear: () => {
            state.start()
            controller.complete(themePrompt(prompt)).then(
                (result: string) => scheduleCallback(() => state.ready(result)),
                (error: Error) => scheduleCallback(() => state.failed(error.message))
            )
        }
    }) {
        Row({ widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped, contentAlignment: Alignment.EndCenter, contentGap: 10 }) {
            if (state.elapsedMs.value > 0) {
                Text(formatElapsedMs(state.elapsedMs.value), { fontSize: 12, textColor: AmbientTheme().colors.foreground.level3 })
            }
            if (state.content.value.length > 0) {
                AiCopyButton(state.content.value)
            }
        }
        if (state.phase.value === AIGenerationPhase.Error) {
            Text(`Error: ${state.errorMessage.value}`)
        } else if (state.content.value.length > 0) {
            withTheme(theme) {
                content()
            }
        } else {
            AISpinner("Generating theme...")
        }
    }
}

function themePrompt(prompt: string): string {
    // Ask for a fixed-schema JSON so the parser never has to guess the shape.
    // "No markdown, no commentary" keeps the raw response fence-free; the parser
    // still strips stray fences defensively.
    return `Generate a color theme for: ${prompt}.\n` +
        `Return exactly one JSON object, no markdown fences, no commentary, with these hex color fields:\n` +
        `{"primary":"#RRGGBB","background":"#RRGGBB","surface":"#RRGGBB","text":"#RRGGBB","accent":"#RRGGBB"}\n` +
        `Pick colors that fit the topic's mood.`
}

/** Extracts the first `{ ... }` JSON object, dropping any markdown fence or prose. */
function extractJsonObject(code: string): string {
    let result = code.trim()
    const newline = result.indexOf("\n")
    if (result.startsWith("```")) {
        if (newline < 0) return "{}"
        result = result.substring(newline + 1)
    }
    const trimmed = result.trimEnd()
    if (trimmed.endsWith("```")) {
        result = trimmed.substring(0, trimmed.length - 3).trimEnd()
    }
    const open = result.indexOf("{")
    const close = result.lastIndexOf("}")
    if (open < 0 || close <= open) return "{}"
    return result.substring(open, close + 1)
}

/** Reads one optional hex color field from the parsed palette, falling back on error. */
function themeColor(el: jsonx.JsonElement, key: string, fallback: Color): Color {
    const node = el.tryGetElement(key)
    if (node === undefined || node.jsonType !== jsonx.JsonType.JsonString) {
        return fallback
    }
    const parsed = Color.parseSafely(node.asString())
    return parsed === undefined ? fallback : parsed
}

/** Builds a [Theme] from the LLM's JSON palette; never throws, falls back to light defaults. */
function themeFromJson(json: string): Theme {
    let primary = Color.create(0x0A59F7)
    let background = Color.create(0xF1F3F5)
    let surface = Color.create(0xFFFFFF)
    let text = Color.create(0xE6000000)
    let accent = Color.create(0xF7CE00)
    try {
        const el = JSON.parseJsonElement(extractJsonObject(json))
        primary = themeColor(el, "primary", primary)
        background = themeColor(el, "background", background)
        surface = themeColor(el, "surface", surface)
        text = themeColor(el, "text", text)
        accent = themeColor(el, "accent", accent)
    } catch (_e) {
        // Malformed LLM output — keep the light defaults below.
    }
    const colors = Colors.fromPalette(
        { primary: primary, error: Color.create(0xE84026), disable: Color.create(0x1A000000) },
        { primary: background, secondary: surface, surface: surface },
        { button: text, level1: text, level2: text, level3: text, level4: text, select: primary },
        { hover: primary, press: primary },
        { rating: accent, success: accent, info: accent, warning: accent },
        { h1: text, h2: text, h3: text, h4: text, h5: text, caption: text, body: text },
    )
    return new Theme(new ThemeDescription(colors), false)
}
