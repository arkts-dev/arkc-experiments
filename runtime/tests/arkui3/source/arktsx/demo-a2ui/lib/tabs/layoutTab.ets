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
    Row,
    Text,
    Container,
    Color,
    indents,
    Alignment,
    SizePolicy,
    CheckBox,
    ToggleButton
} from "arktsx.ui"
import {
    MutableState,
    rememberMutableState,
    Repeat
} from "arkui.incremental.runtime"

import {
    MockSurface,
    Card,
    Column as A2UIColumn,
    Row as A2UIRow,
    Text as A2UIText,
    TextVariant,
    A2UIJustify,
    A2UIAlign
} from "arktsx.a2ui"


@memo
export function TabLayout(): void {
    MockSurface() {
        Column({
            width: 720,
            contentGap: 10,
            padding: indents(10),
            color: Color.gray(240),
        }) {
            Text("Interactive flow layout alignment", { fontSize: 14, foreground: Color.DarkSlateGray })
            const isVertical = rememberMutableState(true)
            Row({
                contentGap: 5,
                color: Color.Transparent,
                sizePolicy: SizePolicy.Wrapped,
            }, () => {
                ToggleButton(isVertical.value, {
                    onClick: () => {
                        isVertical.value = !isVertical.value
                    }
                })
                Text("VerticalOrientation", {
                    foreground: Color.create(0x8482A9),
                })
            })

            const justify: MutableState<A2UIJustify> = rememberMutableState(A2UIJustify.Stretch)
            const align: MutableState<A2UIAlign> = rememberMutableState(A2UIAlign.Start)
            Container({
                height: 100,
                padding: indents(5),
            }) {
                FlowSettings(
                    justify.value,
                    (idx: int) => {
                        justify.value = A2UIJustify.fromValue(idx)
                    },
                    align.value,
                    (idx: int) => {
                        align.value = A2UIAlign.fromValue(idx)
                    },
                )
            }

            Container({
                sizePolicy: SizePolicy.Stretched,
                backgroundColor: Color.gray(180),
                padding: indents(5),
            }) {
                if (isVertical.value) {
                    A2UIColumn({
                        justify: justify.value,
                        align: align.value
                    }) {
                        FlowContent()
                    }

                } else {
                    A2UIRow({
                        justify: justify.value,
                        align: align.value
                    }) {
                        FlowContent()
                    }
                }
            }
        }

    }
}

@memo
function FlowContent() {
    Repeat(5, (i: int) => {
        Column({
            sizePolicy: SizePolicy.Wrapped,
            color: Color.rgba(0, 0, 0, 20),

            // A2UI internals exposed, NEVER USE IT IN PRODUCTION
            flowWeight: 1.0 + 0.5 * (i % 2).toDouble()
        }) {
            Container({
                width: 10 + i * 10,
                height: 30 + i * 10,
                backgroundColor: Color.rgb(200, 100, 100 + i * 20),
                alignment: Alignment.Center,
            })
            A2UIText({
                text: `Ы-${i}`,
                variant: TextVariant.H2
            })
        }
    })
}

@memo
function FlowSettings(
    currentJustify: int,
    justifyChanged: (idx: int) => void,
    currentAlignment: int,
    alignmentChanged: (idx: int) => void,
) {
    Column({
    }) {
        Column({
        }) {
            Text("Choose justify:")
            Row({
                color: Color.Transparent,
                heightPolicy: SizePolicy.Wrapped,
                contentAlignment: Alignment.CenterTop,
                contentGap: 10
            }, () => {
                Repeat(7, (idx: int) => {
                    CheckBox(currentJustify === idx, {
                        buttonSize: 24,
                        buttonUnchecked: Color.Transparent,
                        text: A2UIJustify[A2UIJustify.fromValue(idx)],
                        foreground: Color.create(0x8482A9),
                        onClick: () => {
                            justifyChanged(idx)
                        },
                    })
                })
            })
        }
        Column({
        }) {
            Text("Choose alignment:")
            Row({
                color: Color.Transparent,
                heightPolicy: SizePolicy.Wrapped,
                contentAlignment: Alignment.CenterTop,
                contentGap: 10
            }, () => {
                Repeat(4, (idx: int) => {
                    CheckBox(currentAlignment === idx, {
                        buttonSize: 24,
                        buttonUnchecked: Color.Transparent,
                        text: A2UIAlign[A2UIAlign.fromValue(idx)],
                        foreground: Color.create(0x8482A9),
                        onClick: () => {
                            alignmentChanged(idx)
                        },
                    })
                })
            })
        }
    }
}
