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
    Text as ArkText,
    Container,
    Column as ArkColumn,
    indents,
    size,
    SizePolicy,
    AmbientContext,
    Alignment,
    ImageByPathSVG,
    OnClick,
    AmbientTheme,
    OnDispose,
    ComponentEvent,
    Color
} from "arktsx.ui"
import {
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    UseA2UIStyle,
    DynamicValue,
    ServerAction
} from "./types"
import {
    currentDynamicValueResolver,
    SurfaceState,
} from "./state"
import {
    currentSurfaceManager,
    SurfaceManager,
    ActiveAudio
} from "./surfaceManager"
import {
    MutableState,
    rememberMutableState,
    scheduleCallback,
} from 'arkui.incremental.runtime'
import {
    AudioClient,
    AudioState
} from 'arktsx.audio-client'
import {
    HttpClient
} from "arktsx.http-client"

export class AudioPlayerOptions extends CatalogComponentCommonOptions {
    /** Required: The URL of the audio to play */
    url: DynamicString
    /** Optional: Description of the audio content */
    description?: DynamicString
    /** Optional: Render as animated avatar instead of play/pause button */

    constructor() {
        super()
        this.url = ""
    }

    constructor(id: string, url: DynamicString) {
        super(id)
        this.url = url
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): AudioPlayerOptions | undefined {
        // Check if jsonElement is an object
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            return undefined
        }

        // Parse common properties first (id, accessibility, weight)
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }

        // Extract required url field - DynamicString
        const urlElem = jsonElement.tryGetElement("url")
        if (urlElem === undefined) {
            return undefined
        }
        const url = DynamicParser.parseDynamicString(urlElem)
        if (url === undefined) {
            return undefined
        }

        const options = new AudioPlayerOptions(commonOptions.id, url)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional description field - DynamicString
        const descriptionElem = jsonElement.tryGetElement("description")
        if (descriptionElem !== undefined) {
            const description = DynamicParser.parseDynamicString(descriptionElem)
            if (description !== undefined) {
                options.description = description
            }
        }

        // Extra fields are ignored as per A2UI schema
        return options
    }
}

@memo
export function AudioPlayer(options: AudioPlayerOptions): void {
    const resolver = currentDynamicValueResolver()
    const audioUrl: string = resolver.resolveDynamicString(options.url) ?? ""
    const audioDescription: string = resolver.resolveDynamicString(options.description ?? audioUrl) ?? ""

    // When inside a Surface, the resolver IS the SurfaceState (see provideSurfaceState).
    // Using it directly avoids creating an extra reactive dependency on the
    // CURRENT_SURFACE_STATE_NAME context, which would cause unwanted re-evaluations
    // whenever commands update the surface — resetting ArkAudioPlayer's internal state.
    const surfaceState: SurfaceState | undefined =
        resolver instanceof SurfaceState ? resolver : undefined
    const mgr: SurfaceManager = currentSurfaceManager()

    ArkColumn({
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 5,
        padding: indents(5)
    }) {
        UseA2UIStyle(options)
        AudioPlayerWidget(
            audioUrl,
            mgr,
            options.id,
            surfaceState
        )
        ArkText(audioDescription)
    }
}

@memo
function AudioPlayerWidget(
    audioUrl: string,
    mgr: SurfaceManager,
    componentId: string,
    surfaceState: SurfaceState | undefined,
) {
    const audioState = rememberMutableState<AudioState>(AudioState.IDLE)
    const clientState = rememberMutableState<AudioClient | undefined>(undefined)
    const httpClient = AmbientContext().getHttpClient()

    const handleClick = (): void => {
        if (audioState.value === AudioState.PLAYING) {
            clientState.value?.pause()
            audioState.value = AudioState.PAUSED
        } else if (audioState.value === AudioState.PAUSED) {
            clientState.value?.resume()
            audioState.value = AudioState.PLAYING
        } else {
            playFile(
                audioUrl,
                componentId,
                audioState,
                clientState,
                httpClient,
                mgr,
                surfaceState
            )
        }
    }

    OnDispose((event: ComponentEvent) => {
        const client = clientState.value
        if (client !== undefined) {
            try { client.stop() } catch (_e) { /* already stopped */ }
            clientState.value = undefined
        }
        audioState.value = AudioState.IDLE
    })

    Container({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        color: Color.Yellow,
        alignment: Alignment.Center,
    }) {
        const playing = audioState.value === AudioState.PLAYING
        const icon = playing
            ? 'M1.5 1H3.5V9H1.5V1ZM6.5 1H8.5V9H6.5V1Z'
            : 'M2 1L9 5L2 9V1Z'
        Container({
            size: size(36, 36),
            alignment: Alignment.Center,
        }) {
            OnClick(() => {
                handleClick()
            })
            ImageByPathSVG(icon, {
                foreground: AmbientTheme().colors.foreground.level1,
                size: size(playing ? 25 : 22),
            })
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
    componentId: string,
    audioState: MutableState<AudioState>,
    clientState: MutableState<AudioClient | undefined>,
    httpClient: HttpClient,
    mgr: SurfaceManager,
    surfaceState: SurfaceState | undefined,
) {
    if (!isValidAudioUrl(audioUrl)) {
        console.error('[AudioPlayer] rejected path: ' + audioUrl)
        audioState.value = AudioState.ERROR
        return
    }

    // Stop any previous playback from THIS player
    const prevClient = clientState.value
    if (prevClient !== undefined) {
        try { prevClient.stop() } catch (_e) { /* already stopped */ }
    }

    // Stop the active audio player in this surface manager if it's a different one
    const active = mgr.activeAudio
    if (active !== undefined && active.id !== componentId) {
        try { active.stop() } catch (_e) { }
    }

    const client = new AudioClient(httpClient)

    // Register as the active player in this surface manager
    mgr.activeAudio = new ActiveAudio(componentId, () => { try { client.stop() } catch (_e) { } })

    scheduleCallback(() => {
        clientState.value = client
        audioState.value = AudioState.PLAYING
    })

    client.onCompletion = (): void => {
        scheduleCallback(() => {
            const cur = mgr.activeAudio
            if (cur !== undefined && cur.id === componentId) {
                mgr.activeAudio = undefined
            }
            const context = new Map<string, DynamicValue>()
            context.set('audioId', componentId)
            surfaceState?.invokeServerAction(new ServerAction('audioCompleted', context))

            audioState.value = AudioState.IDLE
        })
    }

    client.onError = (): void => {
        scheduleCallback(() => {
            const cur = mgr.activeAudio
            if (cur !== undefined && cur.id === componentId) {
                mgr.activeAudio = undefined
            }

            audioState.value = AudioState.ERROR
        })
    }

    client.play(audioUrl).catch((_e: Error): void => {
        scheduleCallback(() => {
            const cur = mgr.activeAudio
            if (cur !== undefined && cur.id === componentId) {
                mgr.activeAudio = undefined
            }

            audioState.value = AudioState.ERROR
        })
    })
}