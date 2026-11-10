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
    LazyScrollableList,
    LazyScrollableListStyle,
    Orientation,
    Items,
    rememberLazyScrollAdapter,
    LazyScrollableGrid,
    LazyScrollableGridStyle,
    GridDirection,
    CapacityUnits,
    Divider,
    ToggleButton,
    ScrollBar,
    ScrollBarDisplayMode,
    tr,
} from "arktsx.ui"
import {
    rememberMutableState,
    MutableState,
} from "arkui.incremental.runtime"
import { Title } from "../utils/headers"

const ITEM_COUNT: long = 10000
const COLORS = [
    Color.rgb(100, 149, 237),
    Color.rgb(144, 238, 144),
    Color.rgb(255, 182, 193),
    Color.rgb(255, 218, 185),
    Color.rgb(221, 160, 221),
    Color.rgb(176, 224, 230),
]

@memo
export function TabLazyScroll(): void {
    const showGrid = rememberMutableState(true)

    Column({
        contentGap: 8,
        padding: indents(10),
    }) {
        Title("lazy-scroll-demo")

        Row({
            contentGap: 10,
            sizePolicy: SizePolicy.Wrapped,
        }, () => {
            ToggleButton(showGrid.value, {
                onClick: () => {
                    showGrid.value = !showGrid.value
                }
            })
            Text(showGrid.value ? tr("grid-view") : tr("list-view"), {
                fontSize: 13,
                color: Color.create(0x666666),
            })
        })

        Divider({ height: 1, backgroundColor: Color.gray(200) })

        if (showGrid.value) {
            EndlessLazyGrid()
        } else {
            EndlessLazyList()
        }
    }
}

@memo
function EndlessLazyList(): void {
    const adapter = rememberLazyScrollAdapter()

    Container({
        color: Color.White,
    }) {
        LazyScrollableList({
            lazy: {
                adapter: adapter,
                capacity: 2,
                capacityUnits: CapacityUnits.Pages,
            },
            orientation: Orientation.Vertical,
            contentGap: 4,
            color: Color.White,
        } as LazyScrollableListStyle, () => {
            Items(ITEM_COUNT, (index: long) => {
                const bgColor = COLORS[index.toInt() % COLORS.length]
                Container({
                    height: 60,
                    padding: indents(12, 8),
                    backgroundColor: bgColor,
                    alignment: Alignment.StartCenter,
                }) {
                    Text(tr("item-number", [`${index}`]), {
                        fontSize: 14,
                        color: Color.create(0x333333),
                    })
                }
            })
        })
        ScrollBar(adapter, Orientation.Vertical, {
            displayMode: ScrollBarDisplayMode.Auto,
        })
    }
}

@memo
function EndlessLazyGrid(): void {
    const adapter = rememberLazyScrollAdapter()

    Container({
        color: Color.White,
    }) {
        LazyScrollableGrid({
            lazy: {
                adapter: adapter,
                capacity: 2,
                capacityUnits: CapacityUnits.Pages,
            },
            columns: 3,
            columnsGap: 4,
            rowsGap: 4,
            rowsTemplate: "80",
            direction: GridDirection.Row,
            color: Color.White,
        } as LazyScrollableGridStyle, () => {
            Items(ITEM_COUNT, (index: long) => {
                const bgColor = COLORS[index.toInt() % COLORS.length]
                Container({
                    height: 80,
                    backgroundColor: bgColor,
                    alignment: Alignment.Center,
                }) {
                    Text(`${index}`, {
                        fontSize: 12,
                        color: Color.create(0x333333),
                    })
                }
            })
        })
        ScrollBar(adapter, Orientation.Vertical, {
            displayMode: ScrollBarDisplayMode.Auto,
        })
    }
}
