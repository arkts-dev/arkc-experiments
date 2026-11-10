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
    Component,
    UseStyle,
    ThemeStyle,
    SizePolicy,
    ImageFit,
    OnAppear,
    OnDispose,
    ComponentEvent,
    Color,
} from "arktsx.ui"
import {
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    DynamicValue,
    ServerAction,
    UseA2UIStyle,
} from "./types"
import { parseImageFit } from "./image"
import {
    currentDynamicValueResolver,
    SurfaceState,
} from "./state"
import {
    currentSurfaceManager,
    SurfaceManager,
    ActiveVideo,
} from "./surfaceManager"
import { rememberMutableState } from 'arkui.incremental.runtime'
import {
    VideoViewState,
    VideoView,
    FileVideoSource,
    NetworkVideoSource,
} from "arktsx.video"

export class VideoOptions extends CatalogComponentCommonOptions {
    /** Required: The URL of the video to display */
    url: DynamicString
    /** Optional: How the frame is fitted into the component box (default contain) */
    fit?: ImageFit

    constructor(id: string, url: DynamicString) {
        super(id)
        this.url = url
    }

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): VideoOptions | undefined {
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

        const options = new VideoOptions(commonOptions.id, url)
        // Copy common properties
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        // Parse optional fit field (same vocabulary as the Image component)
        const fitElem = jsonElement.tryGetElement("fit")
        if (fitElem !== undefined && fitElem.jsonType === jsonx.JsonType.JsonString) {
            const fit = parseImageFit(fitElem.asString())
            if (fit !== undefined) {
                options.fit = fit
            }
        }

        return options
    }
}

// Component box height for v1; the frame is letterboxed inside (fit=contain
// default), so aspect is never distorted. Per-width aspect sizing can refine
// this later without a schema change.
const VIDEO_BOX_HEIGHT: int = 220

@memo
export function Video(options: VideoOptions): void {
    const resolver = currentDynamicValueResolver()
    const videoUrl: string = resolver.resolveDynamicString(options.url) ?? ""

    // When inside a Surface, the resolver IS the SurfaceState (see
    // provideSurfaceState) — using it directly avoids a reactive dependency
    // on the surface-name context that would re-evaluate this scope on every
    // command and restart playback (AudioPlayer precedent).
    const surfaceState: SurfaceState | undefined =
        resolver instanceof SurfaceState ? resolver : undefined
    const mgr: SurfaceManager = currentSurfaceManager()

    Component(ThemeStyle("A2UI.Video")) {
        UseA2UIStyle(options)
        UseStyle({ sizePolicy: SizePolicy.Wrapped })
        VideoWidget(
            videoUrl,
            options.fit ?? ImageFit.Contain,
            mgr,
            options.id,
            surfaceState
        )
    }
}

@memo
function VideoWidget(
    videoUrl: string,
    fit: ImageFit,
    mgr: SurfaceManager,
    componentId: string,
    surfaceState: SurfaceState | undefined,
): void {
    // One VideoViewState per loaded URL (load() is once-per-state by
    // contract; a URL change — usually a surface rebuild — gets a fresh
    // component instance and therefore a fresh state).
    const video = rememberMutableState<VideoViewState | undefined>(undefined)

    OnAppear(() => {
        // Creation and loading live in the event, never the render body.
        // Re-appear after a dispose-below has no live state, so it reloads;
        // an appear with a live state (same URL) is a no-op.
        const live = video.value
        const sourceUsable = videoUrl.length > 0 && isValidVideoUrl(videoUrl)
        if (live === undefined && sourceUsable) {
            const state = new VideoViewState()
            // Register as the surface's active video before loading so a
            // second video message can pause this one instead of playing
            // over it.
            mgr.activeVideo = new ActiveVideo(componentId, (): void => {
                state.pause()
            })
            video.value = state
            // No autoplay and no loop: the engine presents the first frame
            // at PREPARED, a tap starts playback with sound, and completion
            // reports to the server (message semantics — play once). The
            // hook fires on the main thread (VideoViewState hops internally).
            state.onCompleted = (): void => {
                if (mgr.activeVideo !== undefined && mgr.activeVideo!.id === componentId) {
                    mgr.activeVideo = undefined
                }
                const context = new Map<string, DynamicValue>()
                context.set('videoId', componentId)
                surfaceState?.invokeServerAction(new ServerAction('videoCompleted', context))
            }
            state.load(sourceForUrl(videoUrl), false).then((ok: boolean): void => {
                if (!ok) {
                    const failed = video.value
                    if (failed !== undefined && failed === state) {
                        failed.close()
                        video.value = undefined
                        if (mgr.activeVideo !== undefined && mgr.activeVideo!.id === componentId) {
                            mgr.activeVideo = undefined
                        }
                    }
                }
            })
        } else if (live === undefined) {
            console.error(`[A2UI Video] rejected source: ${videoUrl}`)
        }
    })

    OnDispose((event: ComponentEvent) => {
        const current = video.value
        if (current !== undefined) {
            if (mgr.activeVideo !== undefined && mgr.activeVideo!.id === componentId) {
                mgr.activeVideo = undefined
            }
            current.close()
            video.value = undefined
        }
    })

    const state = video.value
    if (state !== undefined) {
        Component({
            widthPolicy: SizePolicy.Stretched,
            height: VIDEO_BOX_HEIGHT,
        }) {
            VideoView(state, true, fit)
        }
    } else {
        Component({
            widthPolicy: SizePolicy.Stretched,
            height: VIDEO_BOX_HEIGHT,
            color: Color.rgb(24, 24, 24),
        }) {
            UseStyle({ sizePolicy: SizePolicy.Wrapped })
        }
    }
}

/**
 * Mirrors AudioPlayer's source policy: http(s) URLs, or absolute local paths
 * outside system directories with a known stage-1 container extension.
 */
function isValidVideoUrl(videoUrl: string): boolean {
    if (videoUrl.startsWith('http://') || videoUrl.startsWith('https://')) return true

    if (!videoUrl.startsWith('/')) return false
    if (videoUrl.includes('..')) return false
    if (videoUrl.startsWith('/etc/') || videoUrl.startsWith('/proc/') || videoUrl.startsWith('/sys/') ||
        videoUrl.startsWith('/dev/') || videoUrl.startsWith('/root/') || videoUrl.startsWith('/boot/')) return false

    const lower = videoUrl.toLowerCase()
    return lower.endsWith('.mp4') || lower.endsWith('.ivf')
}

function sourceForUrl(videoUrl: string): FileVideoSource | NetworkVideoSource {
    if (videoUrl.startsWith('http://') || videoUrl.startsWith('https://')) {
        return new NetworkVideoSource(videoUrl)
    }
    return new FileVideoSource(videoUrl)
}
