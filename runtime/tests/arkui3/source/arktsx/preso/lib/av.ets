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

import { memo } from "arkui.incremental.runtime.annotations"
import { MutableState, rememberMutableState, RunEffect, rememberDisposable, scheduleCallback, contextNode } from "arkui.incremental.runtime"
import {
    Alignment,
    Button,
    ButtonViewType,
    Color,
    Column,
    ComponentEvent,
    ComponentNode,
    ComponentType,
    Container,
    DataLoader,
    HorizontalAlignment,
    IconByPathSVG,
    indents,
    OnAppear,
    RoundedCorners,
    Row,
    SizePolicy,
    Text,
    VerticalAlignment,
    ZStack,
} from "arktsx.ui"
import { FileVideoSource, PlaybackState, VideoView, VideoViewState } from "arktsx.video"

import { PointerEvent } from "arktsx.graphics"
import { AudioClient, AudioState } from "arktsx.audio-client"
import { requirePresoCursor, requirePresoSlideIndex } from "./fragment"
import { SlideMediaDeck } from "./slideMedia"
import { currentSlideTheme } from "./theme"
// Re-exported: a deck that drives a player (its own fill button, a shared state
// across two presentations of the same clip) needs to name the type, and the
// deck-facing surface is preso's, not the video module's.
export { VideoViewState } from "arktsx.video"

// Drop-in audio/video; the native codec loads lazily, so a deck that never
// uses them pays nothing. Video decks register a codec backend in their own entry.

/**
 * Resolves a media path against the asset root so a deck's bundled media is
 * reachable regardless of the player's CWD — the same scheme `Image`/`DataLoader`
 * use for `asset://` URLs. Absolute paths and full URLs pass through unchanged.
 */
export function resolveMediaPath(path: string): string {
    if (path.startsWith("asset://")) {
        return (DataLoader.assetRoot ?? ".") + "/" + path.substring("asset://".length)
    }
    if (path.includes("://") || path.startsWith("/")) {
        return path
    }
    return (DataLoader.assetRoot ?? ".") + "/" + path
}

/**
 * The shared slide-video lifecycle: owns a [VideoViewState] released on
 * unmount, and pauses it whenever another slide becomes current (the player
 * keeps neighbor slides mounted for transitions, so unmount alone never
 * happens on navigation — this effect is what silences the deck). With
 * `autoResume` the clip also resumes when its slide becomes current again;
 * manual-control players (play/pause buttons) pass false and drive playback
 * themselves. Returns the state for [VideoView] and load/play/pause calls.
 */
@memo
export function rememberSlideVideoState(autoResume: boolean = true): VideoViewState {
    const cursor = requirePresoCursor()
    const slideIndex = requirePresoSlideIndex()
    // rememberDisposable releases the native decoder when the slide unmounts.
    // close() writes VideoViewState's painter state, which is illegal during
    // the dispose/update phase — hop through scheduleCallback so it runs once
    // the call tree has settled.
    const state = rememberDisposable(
        (): VideoViewState => new VideoViewState(),
        (s?: VideoViewState): void => {
            if (s !== undefined) {
                scheduleCallback((): void => {
                    s.close()
                })
            }
        })
    RunEffect(cursor.value.slideIndex, (current: int): void => {
        if (current != slideIndex) {
            state.pause()
        } else if (autoResume && state.playbackState() == PlaybackState.PAUSED) {
            state.play()
        }
    })
    return state
}

/** A looping video in a rounded frame, autoplaying while its slide is current. */
/**
 * A video panel for a slide.
 *
 * `exportPath` names the file a PPTX should carry when it is not the file the
 * deck plays. The two differ because the decoders differ: preso plays AV1 (the
 * only codec this framework vendors), while PowerPoint embeds H.264 and will
 * not play AV1 without an extension the audience may not have. Leave it `""`
 * when one file serves both.
 *
 * The panel records itself into [SlideMediaDeck] as it composes, because that
 * is the only way the fact reaches an exporter: slide content must be a named
 * `@memo` function, so the deck author cannot pass a video down to the export
 * loop, and the capture callback carries no per-slide payload of its own. The
 * record merges rather than replaces, so a re-composition neither loses the
 * export path nor clears the node the exporter reads the panel's box from.
 */
@memo
export function AutoVideo(path: string, width: int, height: int, loop: boolean = true, exportPath: string = ""): void {
    const theme = currentSlideTheme()
    const state = rememberSlideVideoState(true)
    Container({
        width: width,
        height: height,
        corners: RoundedCorners.dp(theme.radius),
        backgroundColor: theme.surface,
    }) {
        // Recorded from *inside* the container, because that is the only scope
        // in which the current node is this panel: a `Container` composes into
        // its caller's scope, so a `contextNode` call after the block resolves
        // to whatever encloses the whole component instead. The exporter needs
        // the panel's own box to place the picture over the baked poster.
        SlideMediaDeck.record(requirePresoSlideIndex(), path, exportPath,
            contextNode<ComponentNode>(ComponentType.ComponentNode, "AutoVideo"))
        OnAppear((event: ComponentEvent): void => {
            state.load(new FileVideoSource(resolveMediaPath(path)), loop).then((ok: boolean): void => {
                if (ok) {
                    state.play()
                }
            }).catch((e: Error): void => {
                console.error(`[preso] AutoVideo failed to load "${path}": ${e.message}`)
            })
        })
        VideoView(state)
    }
}

/** Background audio for a slide, playing while its slide is current and released on leave. */
@memo
export function AutoAudio(path: string, autoplay: boolean = true): void {
    const cursor = requirePresoCursor()
    const slideIndex = requirePresoSlideIndex()
    const client = rememberDisposable(
        (): AudioClient => new AudioClient(),
        (c?: AudioClient): void => {
            if (c !== undefined) {
                c.close()
            }
        })
    // Plays on the effect's initial run (slide becomes current) and again on
    // re-entry; stop() silences it as soon as the deck moves to another slide.
    RunEffect(cursor.value.slideIndex, (current: int): void => {
        if (current != slideIndex) {
            client.stop()
        } else if (autoplay) {
            client.play(resolveMediaPath(path)).catch((e: Error): void => {
                console.error(`[preso] AutoAudio failed to play "${path}": ${e.message}`)
            })
        }
    })
    Container({ width: 1, height: 1 }) {}
}

/**
 * Options for [AudioPlayer].
 */
export interface AudioPlayerOptions {
    /** Show play/pause controls (default true). */
    // @SuppressWarnings("optional-interface-property")
    controls?: boolean
}

/**
 * Audio playback with presenter controls — the manual counterpart to
 * [AutoAudio]'s autoplay. Pauses when the deck moves off-slide.
 */
@memo
export function AudioPlayer(path: string, options?: AudioPlayerOptions): void {
    const cursor = requirePresoCursor()
    const slideIndex = requirePresoSlideIndex()
    const playing = rememberMutableState<boolean>(false)
    const client = rememberDisposable(
        (): AudioClient => {
            const c = new AudioClient()
            // Sync the toggle back to "Play" when the clip finishes on its own.
            c.onCompletion = (): void => {
                playing.value = false
            }
            return c
        },
        (c?: AudioClient): void => {
            if (c !== undefined) {
                c.close()
            }
        })
    // Off-slide silence, as in AutoVideo/AutoAudio: neighbor slides stay
    // mounted for transitions, so unmount alone never stops the audio. Pause
    // only while actually playing, so a finished clip never throws "Not playing".
    RunEffect(cursor.value.slideIndex, (current: int): void => {
        if (current != slideIndex && client.state === AudioState.PLAYING) {
            client.pause()
            playing.value = false
        }
    })
    if ((options?.controls ?? true) != false) {
        Button({
            text: playing.value ? "⏸ Pause" : "▶ Play",
            width: 160,
            height: 40,
            buttonView: playing.value ? ButtonViewType.Outlined : ButtonViewType.Filled,
            onClick: (event: PointerEvent): void => {
                event.consume()
                const state = client.state
                if (state === AudioState.PLAYING) {
                    client.pause()
                    playing.value = false
                } else if (state === AudioState.PAUSED) {
                    client.resume()
                    playing.value = true
                } else {
                    // Flip the toggle immediately — play() only resolves when the
                    // clip finishes, so waiting on its promise would keep the button
                    // on "Play" for the whole playback.
                    playing.value = true
                    client.play(resolveMediaPath(path)).catch((e: Error): void => {
                        playing.value = false
                        console.error(`[preso] AudioPlayer failed to play "${path}": ${e.message}`)
                    })
                }
            },
        })
    }
}

/**
 * Options for [VideoPlayer].
 */
export interface VideoPlayerOptions {
    /** Loop the clip (default true). */
    // @SuppressWarnings("optional-interface-property")
    loop?: boolean
    /** Show play/pause controls (default true). */
    // @SuppressWarnings("optional-interface-property")
    controls?: boolean
    /** Mutable "fill the slide" flag — when set the video stretches to fill. */
    // @SuppressWarnings("optional-interface-property")
    fill?: MutableState<boolean>
    /** Stretch to fill the available space (a grid cell) instead of fixed size. */
    // @SuppressWarnings("optional-interface-property")
    stretch?: boolean
    /** Shared [VideoViewState] — when provided, the player renders it instead of
     * creating (and reloading) its own, so a grid→full-slide switch is instant. */
    // @SuppressWarnings("optional-interface-property")
    state?: VideoViewState
}

/**
 * Video playback with presenter controls — loads on appear but does not
 * autoplay; the presenter starts it. Pauses when the deck moves off-slide.
 */
@memo
export function VideoPlayer(path: string, width: int, height: int, options?: VideoPlayerOptions, exportPath: string = ""): void {
    const theme = currentSlideTheme()
    const cursor = requirePresoCursor()
    const slideIndex = requirePresoSlideIndex()
    const loop = options?.loop ?? true
    const fillState = options?.fill
    const stretched = (fillState?.value ?? false) || (options?.stretch ?? false)
    const sharedState = options?.state
    const ownState = rememberDisposable(
        (): VideoViewState => new VideoViewState(),
        (s?: VideoViewState): void => {
            if (s !== undefined) {
                scheduleCallback((): void => {
                    s.close()
                })
            }
        })
    const state = sharedState ?? ownState
    // Off-slide silence: pause() is a no-op when not playing, so this is safe
    // regardless of the current state.
    RunEffect(cursor.value.slideIndex, (current: int): void => {
        if (current != slideIndex) {
            state.pause()
        }
    })
    ZStack({
        widthPolicy: stretched ? SizePolicy.Stretched : SizePolicy.Fixed,
        heightPolicy: stretched ? SizePolicy.Stretched : SizePolicy.Fixed,
        width: width,
        height: height,
        corners: RoundedCorners.dp(theme.radius),
    }) {
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            corners: RoundedCorners.dp(theme.radius),
            backgroundColor: theme.surface,
        }) {
            // Same contract as [AutoVideo]: the panel reports itself, and from
            // inside its own container so the box is the panel's rather than
            // the enclosing component's.
            SlideMediaDeck.record(slideIndex, path, exportPath,
                contextNode<ComponentNode>(ComponentType.ComponentNode, "VideoPlayer"))
            OnAppear((event: ComponentEvent): void => {
                // Load only once — a shared state is already prepared, so a
                // grid→full-slide remount must not reload it.
                if (state.playbackState() == PlaybackState.IDLE) {
                    state.load(new FileVideoSource(resolveMediaPath(path)), loop).then((ok: boolean): void => {
                        if (!ok) {
                            console.error(`[preso] VideoPlayer failed to load "${path}"`)
                        }
                    }).catch((e: Error): void => {
                        console.error(`[preso] VideoPlayer failed to load "${path}": ${e.message}`)
                    })
                }
            })
            VideoView(state)
        }
        // Bottom control bar — proper video-player style: a semi-transparent
        // row of circular glyph buttons overlaid at the bottom edge.
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            color: Color.Transparent,
            contentHorizontalAlignment: HorizontalAlignment.Center,
            contentVerticalAlignment: VerticalAlignment.Bottom,
            padding: indents(12),
        }) {
            Row({
                contentGap: 12,
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped,
                verticalAlignment: VerticalAlignment.Center,
            }) {
                if ((options?.controls ?? true) != false) {
                    Container({
                        width: 48,
                        height: 48,
                        alignment: Alignment.Center,
                        corners: RoundedCorners.Circle,
                        // The inverse pair: a surface that runs opposite to the
                        // theme, with content that belongs on it. Over video the
                        // control has to contrast with the *footage*, not with the
                        // deck, and inverting the theme is how M3 says that -- the
                        // alpha-black scrim was an unthemed approximation of it.
                        backgroundColor: theme.inverseSurface,
                        onClick: (event: PointerEvent): void => {
                            event.consume()
                            state.toggle()
                        },
                    }) {
                        // Geometric SVG glyphs (24×24 viewport) — font glyphs sit
                        // off-center on their baseline; paths center exactly.
                        if (state.statusLabel.value == "playing") {
                            IconByPathSVG(22, "M7 5h4v14H7zM13 5h4v14h-4z", { foreground: theme.inverseOnSurface })
                        } else {
                            IconByPathSVG(22, "M9 5v14l10-7z", { foreground: theme.inverseOnSurface })
                        }
                    }
                }
                if (fillState !== undefined) {
                    // @SuppressWarnings("redundant-non-null-assertion")
                    const fs: MutableState<boolean> = fillState!
                    Container({
                        width: 48,
                        height: 48,
                        alignment: Alignment.Center,
                        corners: RoundedCorners.Circle,
                        backgroundColor: theme.inverseSurface,
                        onClick: (event: PointerEvent): void => {
                            event.consume()
                            fs.value = !fs.value
                        },
                    }) {
                        if (fs.value) {
                            IconByPathSVG(20, "M5 16h3v3h2v-5H5v2zm3-8H5v2h5V5H8v3zm6 11h2v-3h3v-2h-5v5zm2-11V5h-2v5h5V8h-3z", { foreground: theme.inverseOnSurface })
                        } else {
                            IconByPathSVG(20, "M7 14H5v5h5v-2H7v-3zm-2-4h2V7h3V5H5v5zm12 7h-3v2h5v-5h-2v3zM14 5v2h3v3h2V5h-5z", { foreground: theme.inverseOnSurface })
                        }
                    }
                }
            }
        }
    }
}

/**
 * Creates a [VideoViewState] owned by the caller rather than a single
 * [VideoPlayer], so several players can share one prepared stream — e.g. a
 * grid cell and its full-slide presentation — and switch between them without
 * reloading the codec.
 */
@memo
export function rememberSharedVideoState(): VideoViewState {
    return rememberDisposable(
        (): VideoViewState => new VideoViewState(),
        (s?: VideoViewState): void => {
            if (s !== undefined) {
                scheduleCallback((): void => {
                    s.close()
                })
            }
        })
}
