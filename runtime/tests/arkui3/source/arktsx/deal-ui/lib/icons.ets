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

// Icon specs are written by a text model, so they are accepted the way a model
// writes them: a name from the framework's icon set in any casing, or a raw SVG
// path when the author has a shape the set does not carry. Mirrors the mermaid
// diagram's resolveIcon (arktsx/diagram/lib/mermaid/icon.ets), which established
// name-first-then-path for model-authored icon references.

import { svgIconByNameLoose } from "arktsx.ui"

/** Glyph size when the author does not give one. */
export const DEFAULT_ICON_SIZE: int = 20

/**
 * Resolves an icon spec to an SVG path, or undefined when it names nothing and
 * is not a path. The renderer draws a visible placeholder for undefined, the
 * way an unknown component name is drawn on screen. A raw path is recognized by
 * its first command; validity is not checked here — the painter validates and
 * discards unparseable data with a console error
 * (framework/lib/graphics/pathPainter.ets).
 */
export function resolveIconPath(spec: string): string | undefined {
    const trimmed = spec.trim()
    if (trimmed.length === 0) {
        return undefined
    }
    const byName = svgIconByNameLoose(trimmed)
    if (byName !== undefined) {
        return byName
    }
    const first = trimmed.substring(0, 1)
    if (first === "M" || first === "m") {
        return trimmed
    }
    return undefined
}

/** The visible placeholder for a spec that resolves to nothing. */
export function unknownIconText(spec: string): string {
    return "(unknown icon: " + spec + ")"
}
