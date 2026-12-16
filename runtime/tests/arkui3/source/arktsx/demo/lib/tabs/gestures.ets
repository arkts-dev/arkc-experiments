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
    Column,
    Component,
    Color,
    indents,
    OnPinch,
    OnRotate,
    PointerEventWithGesture,
    PinchGesture,
    RotateGesture,
    rotateAt,
} from "arktsx.ui"
import { rememberMutableState, } from "arkui.incremental.runtime"
import { Title } from "../utils/headers"

@memo
export function TabGestures(): void {
    const w = rememberMutableState(300)
    const h = rememberMutableState(300)
    const r = rememberMutableState(0)
    Column({ contentGap: 10, padding: indents(10) }) {
        Title("gestures")
    Component({
        color: Color.Red,
        width: w.value,
        height: h.value,
        transforms: rotateAt(r.value.toFloat())
    }) {
        OnPinch({}, (event: PointerEventWithGesture<PinchGesture>) => {
            const zoom = event.gesture.zoomValue
            w.value = (300 * zoom).toInt()
            h.value = (300 * zoom).toInt()
        })
        OnRotate({}, (event: PointerEventWithGesture<RotateGesture>) => {
            r.value = (event.gesture.angle).toInt()
        })
    }
    }
}
