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
import { Title, Title3 } from "../utils/headers"
import {
    Column,
    Row,
    Text,
    Container,
    Color,
    indents,
    Alignment,
    SizePolicy,
    CheckBox,
    Flow,
    Orientation,
    ToggleButton,
    HorizontalAlignment,
    VerticalAlignment,
    tr
} from "arktsx.ui"
import {
    Repeat,
    MutableState,
    rememberMutableState
} from "arkui.incremental.runtime"

@memo
export function TabFlowLayout(): void {
    Column({
        contentGap: 10,
        padding: indents(10),
    }) {
        Title("flowLayout")
        Title3("interactiveFlowLayoutAlignment")

        const isVertical = rememberMutableState(true)
        const stretched = rememberMutableState(true)
        Row({
            contentGap: 5,
            sizePolicy: SizePolicy.Wrapped,
        }, () => {
            ToggleButton(isVertical.value, {
                onClick: () => {
                    isVertical.value = !isVertical.value
                }
            })
            Text(tr("verticalOrientation"), {
                color: Color.create(0x8482A9),
            })
        })
        Row({
            contentGap: 5,
            sizePolicy: SizePolicy.Wrapped,
        }, () => {
            CheckBox(stretched.value, {
                onClick: () => {
                    stretched.value = !stretched.value
                }
            })
            Text(tr("stretchedSizePolicy"), {
                color: Color.create(0x8482A9),
            })
        })

        const horizontalAlignment = rememberMutableState(HorizontalAlignment.Center)
        const verticalAlignment = rememberMutableState(VerticalAlignment.Center)
        Container({
            height: 100,
            padding: indents(5),
        }) {
            FlowSettings(
                verticalAlignment,
                horizontalAlignment
            )
        }
        Container({
            width: 400,
            height: 400,
            backgroundColor: Color.gray(180),
            padding: indents(5),
        }) {
            Flow({
                orientation: isVertical.value
                    ? Orientation.Vertical
                    : Orientation.Horizontal,
                contentVerticalAlignment: verticalAlignment.value,
                contentHorizontalAlignment: horizontalAlignment.value,
                contentGap: 20,
                backgroundColor: Color.gray(140),
            }, () => {
                FlowContent(isVertical, stretched)
            })
        }
        Text(tr("flowWeightHint"), {
            color: Color.create(0x8482A9),
        })
    }
}

@memo
function FlowContent(
    isVertical: MutableState<boolean>,
    stretched: MutableState<boolean>,
): void {
    const staticWeight = rememberMutableState(2)
    const cycledWeight1 = rememberMutableState(1)
    const cycledWeight2 = rememberMutableState(1)
    Container({
        width: 50,
        height: 50,
        backgroundColor: Color.gray(120),
        alignment: Alignment.Center,
    }) {
        Text("fixed", { fontSize: 8 })
    }
    WeightedFlowBox(isVertical, stretched, staticWeight, Color.rgb(200, 100, 120), false)
    WeightedFlowBox(isVertical, stretched, cycledWeight1, Color.rgb(100, 100, 220), true)
    WeightedFlowBox(isVertical, stretched, staticWeight, Color.rgb(200, 100, 160), false)
    WeightedFlowBox(isVertical, stretched, cycledWeight2, Color.rgb(100, 140, 240), true)
}

@memo
function WeightedFlowBox(
    isVertical: MutableState<boolean>,
    stretched: MutableState<boolean>,
    weight: MutableState<int>,
    backgroundColor: Color,
    interactive: boolean,
): void {
    // A width/height key would force SizePolicy.Fixed, so both axes stay
    // Stretched and are bounded with min/max instead: when stretching, the
    // main axis is uncapped (weight split decides its size) and the cross
    // axis is capped at 50; when fixed, min = max = 50 pins both axes.
    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        maxWidth: !isVertical.value && stretched.value ? 10000 : 50,
        maxHeight: isVertical.value && stretched.value ? 10000 : 50,
        minWidth: !isVertical.value && stretched.value ? 0 : 50,
        minHeight: isVertical.value && stretched.value ? 0 : 50,
        flowWeight: weight.value.toDouble(),
        backgroundColor: backgroundColor,
        alignment: Alignment.Center,
        onClick: interactive
            ? () => {
                weight.value = weight.value >= 4 ? 1 : weight.value + 1
            }
            : undefined,
    }) {
        Text(`w=${weight.value}`, { fontSize: 8 })
    }
}

@memo
function FlowSettings(
    currentVerticalAlignment: MutableState<VerticalAlignment>,
    currentHorizontalAlignment: MutableState<HorizontalAlignment>,
) {
    Column({
    }) {
        Column({
        }) {
            const arr: VerticalAlignment[] = [
                VerticalAlignment.Top,
                VerticalAlignment.Center,
                VerticalAlignment.Bottom,
            ]
            Text(tr("chooseVerticalAlignment"))
            Row({
                color: Color.Transparent,
                heightPolicy: SizePolicy.Wrapped,
                contentAlignment: Alignment.CenterTop,
                contentGap: 10
            }, () => {
                Repeat(arr.length, (idx: int) => {
                    const align: VerticalAlignment = arr[idx]
                    CheckBox(currentVerticalAlignment.value === align, {
                        buttonSize: 24,
                        buttonUnchecked: Color.Transparent,
                        text: tr("align" + VerticalAlignment[align]),
                        foreground: Color.create(0x8482A9),
                        onClick: () => {
                            currentVerticalAlignment.value = align
                        },
                    })
                })
            })
        }
        Column({
        }) {
            const arr: HorizontalAlignment[] = [
                HorizontalAlignment.Left,
                HorizontalAlignment.Center,
                HorizontalAlignment.Right,
                HorizontalAlignment.Start,
                HorizontalAlignment.End
            ]
            Text(tr("chooseHorizontalAlignment"))
            Row({
                color: Color.Transparent,
                heightPolicy: SizePolicy.Wrapped,
                contentAlignment: Alignment.CenterTop,
                contentGap: 10
            }, () => {
                Repeat(arr.length, (idx: int) => {
                    const align: HorizontalAlignment = arr[idx]
                    CheckBox(currentHorizontalAlignment.value === align, {
                        buttonSize: 24,
                        buttonUnchecked: Color.Transparent,
                        text: tr("align" + HorizontalAlignment[align]),
                        foreground: Color.create(0x8482A9),
                        onClick: () => {
                            currentHorizontalAlignment.value = align
                        },
                    })
                })
            })
        }
    }
}
