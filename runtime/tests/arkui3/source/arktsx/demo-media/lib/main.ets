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
    ApplicationContext,
    Button,
    ButtonCornersType,
    ButtonViewType,
    ButtonSizeType,
    Color,
    Column,
    Divider,
    DividerAxis,
    Orientation,
    RunApplication,
    stroke,
    Text,
    indents,
    ScrollableBasicFlowTabs,
    TabController,
    TabDescriptor,
    CurrentTabSelectOnClick,
    CurrentTabSelected,
} from "arktsx.ui"
import { Cursor, PointerEvent, FontStyle } from "arktsx.graphics"
import { rememberMutableState, remember, Easing } from "arkui.incremental.runtime"
import { Libc } from "arktsx.libc"
import { Process } from "arktsx.io"

import { TabMascot } from "./tabs/mascot"
import { TabAudioPlayer } from "./tabs/audioplayer"

@memo
export function TabHeader(
    name: string
): void {
    Divider({ axis: DividerAxis.Vertical, backgroundColor: Color.SteelBlue, height: 40 })
    Button({
        width: 120,
        height: 32,
        buttonCorners: ButtonCornersType.Rounded,
        buttonView: ButtonViewType.Filled,
        buttonSize: ButtonSizeType.Small,
        padding: indents(0, 0),
        stroke: stroke(CurrentTabSelected() ? 1.5f : 0),
        onClick: CurrentTabSelectOnClick(),
        cursor: Cursor.Pointer,
    }, () => {
        Text(name, {
            fontStyle: CurrentTabSelected()
                ? FontStyle.BOLD
                : FontStyle.NORMAL,
            fontSize: 11
        })
    })
}

@memo
export function MyApplication(context: ApplicationContext): void {
    Column({
        contentAlignment: Alignment.StartCenter,
        contentGap: 2,
    }) {
        const controller = remember(() => new TabController(Array.of<TabDescriptor>(
            {
                header: @memo()() => { TabHeader("Mascot") },
                content: TabMascot
            },
            {
                header: @memo()() => { TabHeader("AudioPlayer") },
                content: TabAudioPlayer
            },
        ), {
            initialIndex: 0,
            easing: Easing.EaseInOut,
            duration: 1000,
            fadeTo: 0,
            slide: Orientation.Horizontal,
        }))

        ScrollableBasicFlowTabs(controller)
    }
}

export function isHeadless(): boolean {
    return Process.current().getEnv("HEADLESS") == "1" ? true : false
}

export function main(): void {
    Libc.initCrashHandlers()
    const headless = isHeadless()
    RunApplication(MyApplication, {
        appTitle: "Media Demo",
        frameWidth: 1024,
        frameHeight: 768,
        enableDebug: true,
        headless: headless,
        onDeinitApp: () => {
            console.log('[MEDIA-DEMO] on deinit app')
            Libc.exit(0)
        }
    })
}

