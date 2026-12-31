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

import {
    Color,
    SizePolicy,
    Container,
    Alignment,
    size,
    indents,
    OnDispose,
    AmbientContext,
    ImageByPathSVG,
    AmbientTheme,
    Button,
    ButtonViewType,
    Style,
    ComponentEvent
} from "arktsx.ui"
import { memo } from 'arkui.incremental.runtime.annotations'
import {
    MutableState,
    rememberMutableState,
    scheduleCallback,
} from 'arkui.incremental.runtime'
import {
    AudioClient,
    AudioState,
} from 'arktsx.audio-client'
import { HttpClient } from "arktsx.http-client"
import {
    MascotAvatar
} from "./mascot"

export interface PlayerStyle {
    // @SuppressWarnings("optional-interface-property")
    autoPlay?: boolean
    // @SuppressWarnings("optional-interface-property")
    avatar?: boolean
    // TODO: add style for avatar instead of just size
    // @SuppressWarnings("optional-interface-property")
    avatarSize?: number
    // @SuppressWarnings("optional-interface-property")
    onPlayTriggered?: () => void
    // @SuppressWarnings("optional-interface-property")
    onPlay?: () => void
    // @SuppressWarnings("optional-interface-property")
    onCompletion?: () => void
    // @SuppressWarnings("optional-interface-property")
    onError?: () => void
    /**
     * Called by framework when playback starts; provides a function to stop current playback.
     *
     * This callback bridges the gap between the framework layer (which owns the AudioClient)
     * and the caller (e.g. a2ui SurfaceManager) that needs to coordinate exclusive audio
     * across multiple players — without breaking encapsulation.
     */
    // @SuppressWarnings("optional-interface-property")
    onPlaybackStarted?: (stopFn: () => void) => void
}
export literal class AudioPlayerStyle extends Style implements PlayerStyle {
    autoPlay?: boolean
    avatar?: boolean
    avatarSize?: number
    onPlayTriggered?: () => void
    onPlay?: () => void
    onCompletion?: () => void
    onError?: () => void
    onPlaybackStarted?: (stopFn: () => void) => void
}

@memo
export function ArkAudioPlayer(
    filePath: string,
    style?: AudioPlayerStyle
): void {
    const audioState = rememberMutableState<AudioState>(AudioState.IDLE)
    const clientState = rememberMutableState<AudioClient | undefined>(undefined)
    const hasError = rememberMutableState<boolean>(false)
    const httpClient = AmbientContext().getHttpClient()

    // AutoPlay on first render
    if (style?.autoPlay === true && filePath.length > 0 && clientState.value === undefined) {
        scheduleCallback(() => {
            style?.onPlayTriggered?.()
            playFile(filePath, audioState, clientState, httpClient, style, hasError)
        })
    }

    OnDispose((event: ComponentEvent) => {
        const client = clientState.value
        if (client !== undefined) {
            try { client.stop() } catch (_e) { /* already stopped */ }
            clientState.value = undefined
        }
        audioState.value = AudioState.IDLE
        style?.onDispose?.(event)
    })

    const handleClick = (): void => {
        const playing = audioState.value === AudioState.PLAYING
        const paused = audioState.value === AudioState.PAUSED

        if (playing) {
            clientState.value?.pause()
            audioState.value = AudioState.PAUSED
        } else if (paused) {
            clientState.value?.resume()
            audioState.value = AudioState.PLAYING
        } else {
            hasError.value = false
            style?.onPlayTriggered?.()
            playFile(filePath, audioState, clientState, httpClient, style, hasError)
        }
    }

    // TODO: add dependency of style to update AudioAvatar in runtime
    const avatarSize: number = style?.avatarSize ?? 180.0
    if (style?.avatar === true) {
        MascotAvatar(
            audioState.value === AudioState.PLAYING,
            handleClick,
            {
                size: size(avatarSize, avatarSize)
            }
        )
    } else {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            alignment: Alignment.StartTop,
        }) {
            Button({
                onClick: () => { handleClick() },
                buttonView: ButtonViewType.Outlined,
            }) {
            Container({
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped,
                padding: indents(6),
                alignment: Alignment.Center,
            }) {
                ImageByPathSVG(audioState.value === AudioState.PLAYING
                    ? 'M1.5 1H3.5V9H1.5V1ZM6.5 1H8.5V9H6.5V1Z'
                    : 'M2 1L9 5L2 9V1Z', {
                    foreground: hasError.value ? Color.rgb(200, 50, 50) : AmbientTheme().colors.foreground.level1,
                    size: size(audioState.value === AudioState.PLAYING ? 18 : 14),
                })
            }
        }
    }
    }
}

function isValidAudioUrl(
    audioUrl: string
): boolean {
    if (audioUrl.startsWith('http://') || audioUrl.startsWith('https://')) return true

    if (!audioUrl.startsWith('/')) return false
    if (audioUrl.includes('..')) return false
    if (audioUrl.startsWith('/etc/') || audioUrl.startsWith('/proc/') || audioUrl.startsWith('/sys/') ||
        audioUrl.startsWith('/dev/') || audioUrl.startsWith('/root/') || audioUrl.startsWith('/boot/')) return false

    const lower = audioUrl.toLowerCase()
    return lower.endsWith('.wav') || lower.endsWith('.mp3') || lower.endsWith('.ogg') ||
        lower.endsWith('.flac') || lower.endsWith('.aac') || lower.endsWith('.m4a')
}

function playFile(
    audioUrl: string,
    audioState: MutableState<AudioState>,
    clientState: MutableState<AudioClient | undefined>,
    httpClient: HttpClient,
    style: AudioPlayerStyle | undefined,
    hasError: MutableState<boolean>,
) {
    if (!isValidAudioUrl(audioUrl)) {
        console.error('[AudioPlayer] rejected path: ' + audioUrl)
        audioState.value = AudioState.ERROR
        hasError.value = true
        style?.onError?.()
        return
    }

    // Stop any previous playback from THIS player
    const prevClient = clientState.value
    if (prevClient !== undefined) {
        // @SuppressWarnings("redundant-non-null-assertion")
        try { prevClient!.stop() } catch (_e) { /* already stopped */ }
    }

    const client = new AudioClient(httpClient)
    scheduleCallback(() => {
        clientState.value = client
        audioState.value = AudioState.PLAYING
        style?.onPlay?.()
    })

    style?.onPlaybackStarted?.(() => {
        try { client.stop() } catch (_e) { /* already stopped */ }
    })

    client.onCompletion = (): void => {
        scheduleCallback(() => {
            audioState.value = AudioState.IDLE
            style?.onCompletion?.()
        })
    }

    client.onError = (): void => {
        scheduleCallback(() => {
            audioState.value = AudioState.ERROR
            hasError.value = true
            style?.onError?.()
        })
    }

    client.play(audioUrl).catch((_e): void => {
        scheduleCallback(() => {
            audioState.value = AudioState.ERROR
            hasError.value = true
            style?.onError?.()
        })
    })
}