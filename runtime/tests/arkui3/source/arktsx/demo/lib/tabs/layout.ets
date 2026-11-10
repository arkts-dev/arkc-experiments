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
    Component,
    Color,
    indents,
    Alignment,
    SizePolicy,
    CheckBox,
    ScrollableColumn,
    Flow,
    Orientation,
    ToggleButton,
    HorizontalAlignment,
    VerticalAlignment,
    AdaptiveGrid,
    GridDirection,
    tr,
} from "arktsx.ui"
import {
    MutableState,
    rememberMutableState
} from "arkui.incremental.runtime"
import { Repeat } from "arkui.incremental.runtime"
import { Title } from "../utils/headers"

@memo
export function TabLayout(): void {
    ScrollableColumn({
        contentGap: 20,
        color: Color.Transparent,
        padding: indents(10),
    }) {
        Title("layout-demos")

        // Section 1: Basic Row/Column
        Column({
            contentGap: 10,
            padding: indents(10),
            color: Color.gray(240),
        }) {
            Text(tr("row-column-layout"), { fontSize: 14, foreground: Color.DarkSlateGray })
            Row({
                contentGap: 10,
                padding: indents(5),
                color: Color.White,
            }) {
                Repeat(3, (i: int) => {
                    Container({
                        width: 50,
                        height: 50,
                        backgroundColor: Color.rgb(100 + i * 50, 150, 200),
                        alignment: Alignment.Center,
                    }) {
                        Text(i.toString(), { foreground: Color.White })
                    }
                })
            }
            Column({
                contentGap: 5,
                padding: indents(5),
                color: Color.White,
            }) {
                Repeat(4, (i: int) => {
                    Container({
                        width: 100,
                        height: 30,
                        backgroundColor: Color.rgb(200, 150, 100 + i * 40),
                        alignment: Alignment.Center,
                    }) {
                        Text(tr("item-label", [i.toString()]), { foreground: Color.White })
                    }
                })
            }
        }

        // Section 2: Size policies
        Column({
            contentGap: 10,
            padding: indents(10),
            color: Color.gray(240),
        }) {
            Text(tr("size-policies"), { fontSize: 14, foreground: Color.DarkSlateGray })
            // Fixed size
            Row({
                contentGap: 5,
                padding: indents(5),
            }) {
                Text(tr("fixed-size"), { fontSize: 12 })
                Component({
                    width: 80,
                    height: 40,
                    backgroundColor: Color.Coral,
                    sizePolicy: SizePolicy.Fixed,
                    alignment: Alignment.Center,
                })
            }
            // Stretched width
            Row({
                contentGap: 5,
                padding: indents(5),
            }) {
                Text(tr("stretched-size"), { fontSize: 12 })
                Component({
                    height: 40,
                    backgroundColor: Color.LightSeaGreen,
                    sizePolicy: SizePolicy.Stretched,
                    alignment: Alignment.Center,
                })
            }
            // Wrapped size
            Row({
                contentGap: 5,
                padding: indents(5),
            }) {
                Text(tr("wrapped-size"), { fontSize: 12 })
                Container({
                    backgroundColor: Color.Plum,
                    sizePolicy: SizePolicy.Wrapped,
                    padding: indents(10, 20),
                    alignment: Alignment.Center,
                }) {
                    Text(tr("wrapped-text"), { fontSize: 10 })
                }
            }
        }

        // Section 3: Nested layouts
        Column({
            contentGap: 10,
            padding: indents(10),
            color: Color.gray(240),
        }) {
            Text(tr("nested-layouts"), { fontSize: 14, foreground: Color.DarkSlateGray })
            Row({
                contentGap: 10,
            }) {
                Column({
                    contentGap: 5,
                    padding: indents(10),
                    color: Color.LightBlue,
                }) {
                    Text(tr("column-label", ["1"]), { fontSize: 12 })
                    Repeat(3, (i: int) => {
                        Container({
                            width: 60,
                            height: 30,
                            backgroundColor: Color.rgb(150, 200, 100 + i * 30),
                            alignment: Alignment.Center,
                        }) {
                            Text(`C1-${i}`, { fontSize: 8 })
                        }
                    })
                }
                Column({
                    contentGap: 5,
                    padding: indents(10),
                    color: Color.LightPink,
                }) {
                    Text(tr("column-label", ["2"]), { fontSize: 12 })
                    Repeat(2, (i: int) => {
                        Container({
                            width: 70,
                            height: 40,
                            backgroundColor: Color.rgb(200, 100, 150 + i * 40),
                            alignment: Alignment.Center,
                        }) {
                            Text(`C2-${i}`, { fontSize: 8 })
                        }
                    })
                }
            }
        }

        // Section 4: Adaptive grid
        Column({
            contentGap: 10,
            padding: indents(10),
            color: Color.gray(240),
        }) {
            Text(tr("adaptive-grid"), { fontSize: 14, foreground: Color.DarkSlateGray })
            Text(tr("adaptive-grid-fixed"), { fontSize: 10, foreground: Color.Gray })
            Container({
                width: 320,
                color: Color.White,
                padding: indents(8),
            }) {
                AdaptiveGrid({ minCellWidth: 80, columnsGap: 8, rowsGap: 8 }) {
                    Repeat(12, (i: int) => {
                        Container({
                            height: 36 + (i % 3) * 18,
                            backgroundColor: Color.rgb(80 + (i % 4) * 50, 130 + ((i + 1) % 3) * 40, 190 - (i % 5) * 25),
                            alignment: Alignment.Center,
                        }) {
                            Text(i.toString(), { fontSize: 10, foreground: Color.White })
                        }
                    })
                }
            }
            Text(tr("adaptive-grid-fill"), { fontSize: 10, foreground: Color.Gray })
            AdaptiveGrid({ minCellWidth: 120, columnsGap: 10, rowsGap: 10 }) {
                Repeat(9, (i: int) => {
                    Container({
                        height: 44,
                        backgroundColor: Color.rgb(70 + (i % 3) * 60, 160, 120 + (i % 4) * 30),
                        alignment: Alignment.Center,
                    }) {
                        Text(tr("item-label", [i.toString()]), { fontSize: 10, foreground: Color.White })
                    }
                })
            }
            Text(tr("adaptive-grid-horizontal"), { fontSize: 10, foreground: Color.Gray })
            Container({
                height: 200,
                color: Color.White,
                padding: indents(8),
            }) {
                AdaptiveGrid({ minCellHeight: 60, columnsGap: 8, rowsGap: 8, direction: GridDirection.Column }) {
                    Repeat(14, (i: int) => {
                        Container({
                            width: 60,
                            backgroundColor: Color.rgb(160, 90 + (i % 4) * 40, 140 + (i % 3) * 30),
                            alignment: Alignment.Center,
                        }) {
                            Text(`H${i}`, { fontSize: 10, foreground: Color.White })
                        }
                    })
                }
            }
        }
    }
}
