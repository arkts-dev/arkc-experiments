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
 * Typography preset helpers — semantic text style shortcuts using the active theme's Typography values.
 *
 * Use these instead of hardcoded font sizes:
 *
 *   Text("Hello", h1())       // Active theme's H1
 *   Text("Body", body1())     // Active theme's body1
 *   Text("Small", caption())  // Active theme's caption
 *
 * Each preset reads from AmbientTheme() at render time, adapting to dark/light automatically.
 * When used outside a theme context they fall back to the explicit size/weight shown in the doc.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import { TextOptions } from "../components/text"
import { TextStyle } from "../components/text"
import { AmbientTheme } from "./theme"

/**
 * Convert a TextOptions to a TextStyle by extracting the common typography fields.
 */
function toTextStyle(opts: TextOptions): TextStyle {
    return {
        fontSize: opts.fontSize,
        fontStyle: opts.fontStyle,
        fontFamily: opts.fontFamily,
        letterSpacing: opts.letterSpacing,
        lineSpacing: opts.lineSpacing,
        textAlign: opts.textAlign,
    }
}

/**
 * H1: 60px Light.
 */
@memo
export function h1(): TextStyle {
    return toTextStyle(AmbientTheme().typography.h1)
}

/**
 * H2: 48px Light.
 */
@memo
export function h2(): TextStyle {
    return toTextStyle(AmbientTheme().typography.h2)
}

/**
 * H3: 40px Normal.
 */
@memo
export function h3(): TextStyle {
    return toTextStyle(AmbientTheme().typography.h3)
}

/**
 * H4: 34px Normal.
 */
@memo
export function h4(): TextStyle {
    return toTextStyle(AmbientTheme().typography.h4)
}

/**
 * H5: 24px Normal.
 */
@memo
export function h5(): TextStyle {
    return toTextStyle(AmbientTheme().typography.h5)
}

/**
 * H6: 20px Medium.
 */
@memo
export function h6(): TextStyle {
    return toTextStyle(AmbientTheme().typography.h6)
}

/**
 * Subtitle 1: 16px Normal.
 */
@memo
export function subtitle1(): TextStyle {
    return toTextStyle(AmbientTheme().typography.subtitle1)
}

/**
 * Subtitle 2: 14px Medium.
 */
@memo
export function subtitle2(): TextStyle {
    return toTextStyle(AmbientTheme().typography.subtitle2)
}

/**
 * Body 1: 16px Normal.
 */
@memo
export function body1(): TextStyle {
    return toTextStyle(AmbientTheme().typography.body1)
}

/**
 * Body 2: 14px Normal.
 */
@memo
export function body2(): TextStyle {
    return toTextStyle(AmbientTheme().typography.body2)
}

/**
 * Button label: 14px Medium.
 */
@memo
export function buttonLabel(): TextStyle {
    return toTextStyle(AmbientTheme().typography.button)
}

/**
 * Caption: 12px Normal.
 */
@memo
export function caption(): TextStyle {
    return toTextStyle(AmbientTheme().typography.caption)
}

/**
 * Overline: 10px Normal.
 */
@memo
export function overline(): TextStyle {
    return toTextStyle(AmbientTheme().typography.overline)
}
