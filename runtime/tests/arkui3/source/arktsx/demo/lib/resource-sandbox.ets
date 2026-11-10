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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    Color,
    Container,
    shadow,
    stroke,
    Text,
    indents,
    ScrollableColumn,
    Column,
    FontFamily,
    size,
    Row,
    shadowBlur,
    shadowInner,
    linearGradientByDirection,
    radialGradient,
    shadowVoluminousInner,
    shadowVoluminousOuter,
    filters,
    transforms,
    rememberSliderState,
    Slider,
    SizePolicy,
    tr,
    FontLoader,
} from "arktsx.ui"
import {
    FontStyle,
} from "arktsx.graphics"
import { $r } from './res/resources'

@memo
export function ResourceSandbox(): void {
    ScrollableColumn({ color: Color.Gray, contentGap: 20, padding: indents(10, 20, 10, 0) }) {
        Text("Strings:")
        Column({ sizePolicy: SizePolicy.Wrapped, contentGap: 10, color: Color.Transparent }) {
            Text($r.strings.appName)
            Text($r.strings.greeting)
            Text($r.strings.extra)
        }
        Text("Colors:")
        Column({ sizePolicy: SizePolicy.Wrapped, contentGap: 10, color: Color.Transparent }) {
            Text($r.colors.background.toString())
            Text($r.colors.primary.toString())
            Text($r.colors.secondary.toString())
            Text($r.colors.surface.toString())
            Text($r.colors.text.toString())
            Text($r.colors.textSecondary.toString())
            Text($r.colors.app.toString())
            Text($r.colors.overlay.toString())
            Text($r.colors.shadow.toString())
            Text($r.colors.transparent.toString())
        }
        Text("Drawables:")
        Column({ sizePolicy: SizePolicy.Wrapped, contentGap: 10, color: Color.Transparent }) {
            Text($r.drawables.demo)
        }
        Text("Fonts:")
        Column({ sizePolicy: SizePolicy.Wrapped, contentGap: 10, color: Color.Transparent }) {
            Text($r.fonts.harmonyOsSans + " 😊🐨🌱", {
                fontFamily: FontFamily.fromUrl($r.fonts.harmonyOsSans),
            })
            Text($r.fonts.harmonyOsSansCondensed + " 😊🐨🌱", {
                fontFamily: FontFamily.fromUrl($r.fonts.harmonyOsSansCondensed),
            })
            Text($r.fonts.hmoscolorEmojiCompat + " 😊🐨🌱", {
                fontFamily: FontFamily.fromUrl($r.fonts.hmoscolorEmojiCompat),
            })
        }
        Text("Bools:")
        Column({ sizePolicy: SizePolicy.Wrapped, contentGap: 10, color: Color.Transparent }) {
            Text($r.bools.allowUserInteraction.toString())
            Text($r.bools.enableAnimations.toString())
            Text($r.bools.showDebugInfo.toString())
            Text($r.bools.useDarkTheme.toString())
        }
        Text("Numbers:")
        Column({ sizePolicy: SizePolicy.Wrapped, contentGap: 10, color: Color.Transparent }) {
            Text($r.numbers.defaultFontSize.toString())
            Text($r.numbers.maxWidth.toString())
            Text($r.numbers.padding.toString())
        }
        Text("Raws:")
        Column({ sizePolicy: SizePolicy.Wrapped, contentGap: 10, color: Color.Transparent }) {
            Text($r.raw.css.themeMockV1.toString())
            Text($r.raw.css.themeMockV2.toString())
            Text($r.raw.css.themeMockV3.toString())
            Text($r.raw.css.themeMockV4.toString())
            Text($r.raw.css.themeMockV5.toString())
            Text($r.raw.css.themeMockV6.toString())
            Text($r.raw.css.themeMockV7.toString())
            Text($r.raw.css.themeMockV8.toString())
            Text($r.raw.json.themeMockV1.toString())
            Text($r.raw.json.themeMockV2.toString())
            Text($r.raw.json.themeMockV3.toString())
            Text($r.raw.json.themeMockV4.toString())
            Text($r.raw.json.themeMockV5.toString())
            Text($r.raw.json.themeMockV6.toString())
            Text($r.raw.json.themeMockV7.toString())
            Text($r.raw.json.themeMockV8.toString())
            Text($r.raw.demoAnim.toString())
        }
    }
}