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
import { Title } from "../utils/headers"
import { Column, Text, Container, Row, Button,
         Color, indents, roundedCornersPct, shadow, filters, matrix,
         position, Position, Alignment, SizePolicy, tr } from "arktsx.ui"
import { rememberMutableState } from "arkui.incremental.runtime"
import { mat44, Mat44, PointerEvent, KeyboardEvent, Key } from "arktsx.graphics"
import { TextBox } from "../components/textbox"

@memo
export function TabFilters(): void {
    const mat = rememberMutableState<Mat44>(mat44().translate({ x: 125, y: 125})
                            .concat(Mat44.perspective(1000))
                            .concat(mat44().rotate({ angle: 0, x : 1, y: 0, }))
                            .concat(mat44().rotate({ angle: 45, x : 0, y: 1, }))
                            .concat(mat44().translate({ x: -125, y: -125})))
    const rotateXAxeAngle = rememberMutableState(0f)
    const rotateYAxeAngle = rememberMutableState(45f)
    const pointerPress = rememberMutableState(Position.Zero)
    Column({ contentGap: 10, padding: indents(10) }) {
        Title("filters")
        TextBox(tr("opacity"), { filters: filters().opacity(0.5f) })
        TextBox(tr("blur"), { filters: filters().blur(1) })
        TextBox(tr("invert"), { filters: filters().invert(1) })
        TextBox(tr("sepia"), { filters: filters().sepia(1) })
        TextBox(tr("filterRotation", [rotateXAxeAngle.value.toString(), rotateYAxeAngle.value.toString()]), {})
        Container({ color: Color.Transparent, clippable: true }) {
            Column({ color: Color.Transparent, contentAlignment: Alignment.Center }) {
                Row({ color: Color.Transparent, contentAlignment: Alignment.Center }) {
                    Container({ color: Color.Red }) {}
                    Container({ color: Color.Green }) {}
                }
                Container({ color: Color.Transparent }) {
                    Container({ color: Color.Blue }) {}
                }
            }
            Container({
                sizePolicy: SizePolicy.Wrapped,
                color: Color.Transparent,
                transforms: matrix(mat.value),
            }) {
                Container({
                    width: 250, height: 250,
                    padding: indents(20),
                    corners: roundedCornersPct(10),
                    shadow: shadow(10, Color.Black, true),
                    color: Color.White.withAlpha(100),
                    filters: filters().blur(50).glass(),
                    // Fix transforms
                    onPointerDown: (event: PointerEvent) => {
                        pointerPress.value = position(event.x.toFloat(), event.y.toFloat())
                    },
                    onPointerDrag: (event: PointerEvent) => {
                        rotateYAxeAngle.value += (event.x.toFloat() - pointerPress.value.x) / 2
                        rotateXAxeAngle.value -= (event.y.toFloat() - pointerPress.value.y) / 2
                        pointerPress.value = position(event.x.toFloat(), event.y.toFloat())
                        mat.value = mat44().translate({ x: 125, y: 125})
                            .concat(Mat44.perspective(1000))
                            .concat(mat44().rotate({ angle: rotateXAxeAngle.value, x : 1, y: 0, }))
                            .concat(mat44().rotate({ angle: rotateYAxeAngle.value, x : 0, y: 1, }))
                            .concat(mat44().translate({ x: -125, y: -125}))
                    },
                    onKeyDown: (event: KeyboardEvent) => {
                    if (event.key === Key.Left) {
                        rotateYAxeAngle.value -= 1
                        mat.value = mat44().translate({ x: 125, y: 125})
                            .concat(Mat44.perspective(1000))
                            .concat(mat44().rotate({ angle: rotateXAxeAngle.value, x : 1, y: 0, }))
                            .concat(mat44().rotate({ angle: rotateYAxeAngle.value, x : 0, y: 1, }))
                            .concat(mat44().translate({ x: -125, y: -125}))
                    }
                    if (event.key === Key.Right) {
                        rotateYAxeAngle.value += 1
                        mat.value = mat44().translate({ x: 125, y: 125})
                            .concat(Mat44.perspective(1000))
                            .concat(mat44().rotate({ angle: rotateXAxeAngle.value, x : 1, y: 0, }))
                            .concat(mat44().rotate({ angle: rotateYAxeAngle.value, x : 0, y: 1, }))
                            .concat(mat44().translate({ x: -125, y: -125}))
                    }
                    if (event.key === Key.Up) {
                        rotateXAxeAngle.value -= 1
                        mat.value = mat44().translate({ x: 125, y: 125})
                            .concat(Mat44.perspective(1000))
                            .concat(mat44().rotate({ angle: rotateXAxeAngle.value, x : 1, y: 0, }))
                            .concat(mat44().rotate({ angle: rotateYAxeAngle.value, x : 0, y: 1, }))
                            .concat(mat44().translate({ x: -125, y: -125}))
                    }
                    if (event.key === Key.Down) {
                        rotateXAxeAngle.value += 1
                        mat.value = mat44().translate({ x: 125, y: 125})
                            .concat(Mat44.perspective(1000))
                            .concat(mat44().rotate({ angle: rotateXAxeAngle.value, x : 1, y: 0, }))
                            .concat(mat44().rotate({ angle: rotateYAxeAngle.value, x : 0, y: 1, }))
                            .concat(mat44().translate({ x: -125, y: -125}))
                    }
                },
                }) {
                    Text(tr("glass"), { fontSize: 40, color: Color.White })
                    Button({
                        alignment: Alignment.CenterBottom,
                        text: tr("reset"),
                        onClick: (event: PointerEvent) => {
                            rotateXAxeAngle.value = 0
                            rotateYAxeAngle.value = 0
                            pointerPress.value = Position.Zero
                            mat.value = mat44()
                            event.consume()
                        }
                    })
                }
            }
        }
    }
}
