/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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
import { CanvasCore, Color, OnDispose, ComponentEvent, Style } from "arktsx.ui"
import { Canvas, RoundedRectangle } from "arktsx.graphics"
import { rememberAnimatedState, timeAnimation } from 'arkui.incremental.runtime'
import { ShaderController } from "./shader-controller"

@memo
export function ShaderCanvas(
    controller: ShaderController,
    style: Style,
    onUpdate?: (timeSeconds: number) => void,
    @memo content?: () => void
): void {
    const anim = rememberAnimatedState(() => timeAnimation(time => time), true)

    // The caller's style governs sizing (width/height/policies); only the
    // background is forced transparent — the shader owns its background
    // (add the SpaceBackground part for an opaque deep-space fill).
    CanvasCore({
        width: style.width,
        height: style.height,
        widthPolicy: style.widthPolicy,
        heightPolicy: style.heightPolicy,
        backgroundColor: Color.Transparent,
    }, (canvas: Canvas, rect: RoundedRectangle) => {
        const timeSeconds: number = anim.value.toDouble() / 1000.0
        if (onUpdate) {
            // @SuppressWarnings("redundant-non-null-assertion")
            onUpdate!(timeSeconds)
        }
        controller.renderFrame(canvas, rect.left.toInt(), rect.top.toInt(), rect.width.toInt(), rect.height.toInt(), timeSeconds)
    })

    OnDispose((event: ComponentEvent) => {
        controller.close()
    })

    content?.()
}
