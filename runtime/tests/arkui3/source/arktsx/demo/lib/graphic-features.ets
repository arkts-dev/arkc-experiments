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
    size,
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
    tr,
} from "arktsx.ui"
import { Point } from "arktsx.graphics"
import { RuntimeProfiler, rememberMutableState, remember, Easing } from "arkui.incremental.runtime"

@memo
function Rotation() {
    const slider = rememberSliderState(0.0)
    Column({ color: Color.Transparent, height: 200, contentGap: 20 } ) {
        Container({transforms: transforms().rotateAt(slider.value.toFloat()), color: Color.Magenta, size: size(100, 100) })
        Slider(slider, {
            start: 0,
            end: 360,
            step: 1,
            showTips: true,
        })
    }
}

@memo
export function GraphicsFeatures(): void {
    ScrollableColumn({ color: Color.Gray, contentGap: 20, padding: indents(10, 20, 10, 0), cacheable: true }) {
        Text(tr("transforms-label"))
        Rotation()
        Container({ transforms: transforms().translateAt(-20, -5), color: Color.White, size: size(200, 20) })
        Container({ transforms: transforms().scaleAt(1.5f, 1.5f), color: Color.White, size: size(200, 20) })
        Container({ transforms: transforms().rotateAt(10), color: Color.White, size: size(200, 20) })

        // Text("filters:")
        Container({ filters: filters().opacity(0.1f), color: Color.White, size: size(200, 20) }) { Text(tr("opacity"), { color: Color.Black }) }
        Container({ filters: filters().blur(10), color: Color.White, size: size(200, 20) }) { Text(tr("blur"), { color: Color.Black }) }
        Container({ filters: filters().invert(1), color: Color.Yellow, size: size(200, 20) }) { Text(tr("invert"), { color: Color.Black }) }
        Container({ filters: filters().sepia(1), color: Color.White, size: size(200, 20) }) { Text(tr("sepia"), { color: Color.Black }) }

        Text(tr("shadow-label"))
        Container({ shadow: shadow(), color: Color.White, size: size(200, 20) })
        Container({ shadow: shadowBlur(), color: Color.White, size: size(200, 20) })
        Container({ shadow: shadowInner(Point.create(0f, 0f), 5, Color.Black), color: Color.White, size: size(200, 20) })
        Container({ shadow: shadowVoluminousInner(), color: Color.White, size: size(200, 20) })
        Container({ shadow: shadowVoluminousOuter(), color: Color.White, size: size(200, 20) })

        Text(tr("gradient-label"))
        Container({ gradient: linearGradientByDirection(90, [Color.Magenta, Color.Orange], [0, 1]), color: Color.White, size: size(200, 20) })
        Container({ gradient: radialGradient(100, 10, 100, [Color.Magenta, Color.Orange], [0, 0.1]), color: Color.White, size: size(200, 20) })

        Text(tr("stroke-label"))
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
        Container({ //filters: filters().blur(10),
            stroke: stroke(5, Color.Green), color: Color.Orange, size: size(200, 20) })
    }
}