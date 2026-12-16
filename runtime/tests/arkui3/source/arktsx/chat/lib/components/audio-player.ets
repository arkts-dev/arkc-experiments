/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import { ArkAudioPlayer } from 'arktsx.media'
import {
    CustomComponentDescriptor,
    CustomChildrenMode,
    CustomComponentRegistry,
    ComponentCommonOptions,
    ServerAction,
    DynamicValue,
    ActiveAudio,
    currentSurfaceState,
    currentSurfaceManager,
} from 'arktsx.a2ui'

@memo
function AudioPlayerRender(
    props: ComponentCommonOptions,
    @memo content?: () => void
): void {
    const rawJson = props.rawJson
    const url = rawJson?.tryGetString("url") ?? ""
    const autoPlay = rawJson?.tryGetElement("autoPlay")?.asBoolean() ?? false
    const avatar = rawJson?.tryGetElement("avatar")?.asBoolean() ?? false

    const surfaceState = currentSurfaceState()
    const mgr = currentSurfaceManager()
    const componentId = props.id

    ArkAudioPlayer(url, {
        avatar: avatar,
        autoPlay: autoPlay,
        onPlayTriggered: () => {
        },
        onPlaybackStarted: (stopFn: () => void) => {
            // Stop the active audio player in this surface manager if it's a different one
            const componentId = props.id
            const active = mgr.activeAudio
            if (active !== undefined && active.id !== componentId) {
                try { active.stop() } catch (_e) { }
            }

            // Register self as the active player with a working stop function
            mgr.activeAudio = new ActiveAudio(componentId, stopFn)
        },
        onCompletion: () => {
            const cur = mgr.activeAudio
            if (cur !== undefined && cur.id === componentId) {
                mgr.activeAudio = undefined
            }

            // @SuppressWarnings("constant-condition")
            if (surfaceState !== undefined) {
                const context = new Map<string, DynamicValue>()
                context.set('audioId', componentId)
                surfaceState.invokeServerAction(new ServerAction('audioCompleted', context))
            }
        },
        onError: () => {
            const cur = mgr.activeAudio
            if (cur !== undefined && cur.id === componentId) {
                mgr.activeAudio = undefined
            }
        },
        onDispose: () => {
            const active = mgr.activeAudio
            if (active !== undefined && active.id === componentId) {
                mgr.activeAudio = undefined
            }
        }
    })
}

/**
 * Register AudioPlayer as an A2UI custom component.
 *
 * JSON schema:
 * { "component": "AudioPlayer", "id": "ap1", "url": "https://example.com/audio.mp3" }
 *
 * Props:
 *   url (required) - audio URL to play
 *   autoPlay (optional, boolean) - start playing immediately
 *   avatar (optional, boolean) - render as animated avatar instead of play/pause button
 */
export function registerAudioPlayer(registry: CustomComponentRegistry): void {
    registry.register(
        new CustomComponentDescriptor(
            "AudioPlayer",
            CustomChildrenMode.None,
            AudioPlayerRender
        )
    )
}
