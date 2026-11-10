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
import { remember, scheduleCallback } from "arkui.incremental.runtime"
import { Alignment, AmbientTheme, SVGImage, Size, SizePolicy, Text, VBox } from "arktsx.ui"
import { ambientAIController } from "../controller"
import { AIGenerationPhase, AIGenerationState } from "../generation"

const SVG_IMAGE_PROMPT = `You are an SVG image generator. Produce a single self-contained SVG.

Requirements:
- Output ONLY the SVG markup — no prose, no markdown fences.
- Square viewBox="0 0 24 24" so it scales cleanly to any size.
- Colorful background: a full-bleed <rect> (optionally rounded, rx≈6) filled with a <linearGradient> running from the BOTTOM-LEFT corner to the TOP-RIGHT corner (x1="0" y1="1" x2="1" y2="0"). Use 2-3 vivid, harmonious colors.
- On top of the gradient, draw a simple, recognizable glyph matching the prompt, centered, in white or a contrasting color.
- Keep the glyph minimal and geometric so it reads clearly at small sizes.`

/** Pull the <svg>…</svg> block out of an LLM reply (strips markdown fences / prose). */
function extractSvg(text: string): string {
    let candidate = text
    // Strip a markdown code fence (```svg … ```) if present.
    const fence = text.indexOf('```')
    if (fence >= 0) {
        const fenceEnd = text.indexOf('```', fence + 3)
        if (fenceEnd >= 0) {
            candidate = text.substring(fence + 3, fenceEnd)
        }
    }
    const start = candidate.toLowerCase().indexOf('<svg')
    if (start < 0) return ""
    const end = candidate.toLowerCase().indexOf('</svg>', start)
    if (end < 0) return ""
    return candidate.substring(start, end + "</svg>".length).trim()
}

/**
 * AISVGImage — prompt-driven SVG image. The text LLM produces a self-contained
 * SVG (with a colorful bottom-left → top-right gradient background), rendered
 * via the framework SVGImage component inside a fixed-size box.
 */
@memo
export function AISVGImage(prompt: string, size: Size): void {
    const controller = ambientAIController()
    const state = remember(() => new AIGenerationState())

    VBox({
        widthPolicy: SizePolicy.Fixed,
        heightPolicy: SizePolicy.Fixed,
        width: size.width,
        height: size.height,
        alignment: Alignment.Center,
        onAppear: () => {
            state.start()
            controller.complete(`${SVG_IMAGE_PROMPT}\n\nImage prompt: ${prompt}`).then(
                (svg: string) => scheduleCallback(() => {
                    const clean = extractSvg(svg)
                    if (clean.length > 0) {
                        state.ready(clean)
                    } else {
                        state.failed("SVG generation returned no SVG")
                    }
                }),
                (error: Error) => scheduleCallback(() => state.failed(error.message))
            )
        }
    }) {
        if (state.phase.value === AIGenerationPhase.Error) {
            Text(`Error: ${state.errorMessage.value}`)
        } else if (state.phase.value === AIGenerationPhase.Ready && state.content.value.length > 0) {
            SVGImage(state.content.value)
        } else {
            Text("Generating SVG...", { fontSize: 10, textColor: AmbientTheme().colors.foreground.level3 })
        }
    }
}
