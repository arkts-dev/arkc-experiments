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
    Color,
    Column,
    Text,
    Alignment,
} from "arktsx.ui"
import { ArkAudioPlayer } from 'arktsx.media'
import { rememberMutableState } from 'arkui.incremental.runtime'

/**
 * Demo tab for the ArkAudioPlayer component.
 * Plays a test MP3 file with play/pause controls.
 */
@memo
export function TabAudioPlayer(): void {
    const errorCount = rememberMutableState<number>(0.0)

    Column({
        contentAlignment: Alignment.Center,
        contentGap: 20,
    }) {
        Text("AudioPlayer Demo", {
            fontSize: 20,
            color: Color.White,
        })

        ArkAudioPlayer("", {
            avatar: true,
            onPlay: () => {
                console.log("[AudioPlayerDemo] Playback started")
            },
            onCompletion: () => {
                console.log("[AudioPlayerDemo] Playback completed")
            },
            onError: () => {
                errorCount.value++
                console.error("[AudioPlayerDemo] Playback error")
            }
        })

        Text(`Errors: ${errorCount.value}`, {
            fontSize: 14,
            color: Color.Gray,
        })
    }
}
