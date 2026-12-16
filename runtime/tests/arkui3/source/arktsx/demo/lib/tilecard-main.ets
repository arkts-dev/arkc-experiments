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
import {
    Alignment,
    AmbientWindow,
    ApplicationContext,
    Color,
    Column,
    Container,
    Row,
    RoundedCorners,
    RunApplication,
    SizePolicy,
    Text,
    TileCard,
    TileCardArea,
    getGraspProxyEnv,
    indents,
} from 'arktsx.ui'
import { FontStyle, PointerEvent } from 'arktsx.graphics'
import { rememberMutableState } from 'arkui.incremental.runtime'
import { Libc } from 'arktsx.libc'
import { Process } from 'arktsx.io'

/*
A standalone showcase for the [TileCard] framework component. It runs as its
own app (not a tab of the heavy demo) with a phone-sized window, and lets you
switch between phone / foldable / tablet form factors with the header buttons
(the same pattern the chat app uses). Resizing the window shows how the card's
tiles reflow across form factors while staying on a regular, non-overlapping
grid.
*/

const FORM_PHONE = 'phone'
const FORM_FOLDABLE = 'foldable'
const FORM_TABLET = 'tablet'

@memo
function FormFactorButton(label: string, active: boolean, onSelect: (event: PointerEvent) => void): void {
    Container({
        widthPolicy: SizePolicy.Wrapped,
        height: 26,
        padding: indents(10, 0, 10, 0),
        color: active ? Color.White : Color.Transparent,
        alignment: Alignment.Center,
        corners: RoundedCorners.Circle,
        onClick: onSelect,
    }) {
        Text(label, {
            fontSize: 11,
            fontStyle: FontStyle.BOLD,
            color: active ? Color.rgb(70, 130, 180) : Color.White,
        })
    }
}

@memo
function TileCardMosaic(): void {
    TileCard({
        minCellWidth: 120,
        cellHeight: 96,
        columnsGap: 8,
        rowsGap: 8,
    }) {
        // A 2x2 hero tile.
        TileCardArea({ columnSpan: 2, rowSpan: 2 }, { backgroundColor: Color.rgb(70, 130, 180) }) {
            Text('Hero', { fontSize: 18, fontStyle: FontStyle.BOLD, color: Color.White })
        }
        // Two 1x1 tiles.
        TileCardArea({}, { backgroundColor: Color.rgb(200, 210, 225) }) {
            Text('A', { fontSize: 14, color: Color.DarkSlateGray })
        }
        TileCardArea({}, { backgroundColor: Color.rgb(150, 200, 170) }) {
            Text('B', { fontSize: 14, color: Color.DarkSlateGray })
        }
        // A 2x1 strip across two columns.
        TileCardArea({ columnSpan: 2 }, { backgroundColor: Color.rgb(240, 200, 130) }) {
            Text('Footer', { fontSize: 14, color: Color.DarkSlateGray })
        }
    }
}

@memo
function TileCardDemoApp(context: ApplicationContext): void {
    const activeForm = rememberMutableState<string>(FORM_PHONE)
    const window = AmbientWindow()
    Column({
        color: Color.rgb(240, 242, 245),
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        contentAlignment: Alignment.CenterTop,
    }) {
        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            color: Color.rgb(70, 130, 180),
            contentAlignment: Alignment.RightTop,
            contentGapStretched: true,
            padding: indents(12, 10, 12, 10),
        }) {
            Text('TileCard', { fontSize: 18, fontStyle: FontStyle.BOLD, color: Color.White })
            Row({
                contentGap: 4,
                contentAlignment: Alignment.Center,
                heightPolicy: SizePolicy.Wrapped,
            }) {
                FormFactorButton('Phone', activeForm.value === FORM_PHONE, () => {
                    activeForm.value = FORM_PHONE
                    window.resizeFrame(440, 900)
                })
                FormFactorButton('Fold', activeForm.value === FORM_FOLDABLE, () => {
                    activeForm.value = FORM_FOLDABLE
                    window.resizeFrame(870, 950)
                })
                FormFactorButton('Tablet', activeForm.value === FORM_TABLET, () => {
                    activeForm.value = FORM_TABLET
                    window.resizeFrame(1500, 1000)
                })
            }
        }
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            padding: indents(12),
            color: Color.Transparent,
        }) {
            TileCardMosaic()
        }
    }
}

function isHeadless(): boolean {
    return Process.current().getEnv('HEADLESS') === '1'
}

export function main(): void {
    Libc.initCrashHandlers()
    RunApplication(TileCardDemoApp, {
        appTitle: 'TileCard Demo',
        frameWidth: 440,
        frameHeight: 900,
        enableDebug: true,
        resizable: true,
        headless: isHeadless(),
        graspUrl: getGraspProxyEnv(),
        onDeinitApp: () => {
            Libc.exit(0)
        },
    })
}
