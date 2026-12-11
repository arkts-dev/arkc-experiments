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
import { Title } from "../utils/headers"
import { MutableState, remember, rememberMutableState } from 'arkui.incremental.runtime'
import { Column, Row, Container, Color, Text, RoundedCorners, indents, SizePolicy, OnAppear, OnDispose, ComponentEvent, OnClick, OnPointerDrag, OnResize, ComponentBoundsChangedEvent } from "arktsx.ui"
import { PointerEvent } from "arktsx.graphics"
import { ShaderCanvas, VideoViewState, VideoView, FileVideoSource } from "arktsx.video"
import { VideoTabState, PlasmaTouchState, createPlasmaController, createAvatarController } from "./video-shader"

// Real decode-backed video fixtures (same encodes the module tests verify
// against). Paths are relative to arktsx/demo, where `npm run demo` executes.
const FIXTURE_IVF = "../video/test/fixtures/av1-320x180.ivf"
const FIXTURE_MP4 = "../video/test/fixtures/av1-320x180.mp4"
// Big Buck Bunny (Blender Foundation, CC-BY 3.0), AV1 + MP3 — has a real
// audio track, so it exercises the M5 audio-master sync path.
const FIXTURE_BBB = "../video/test/fixtures/bigbuckbunny-av1-mp3.mp4"
const SEEK_STEP_US: long = 5000000 // ±5 s

// Simple labeled control button. The framework Button renders its theme fill
// (blue) regardless of an explicit backgroundColor, so these use a plain
// Container + OnClick for a predictable neutral look.
@memo
function VideoButton(label: string, fill: Color, onClick: () => void): void {
    Container({
        color: fill,
        corners: RoundedCorners.dp(6),
        padding: indents(14, 6, 14, 6),
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        OnClick((event: PointerEvent) => { onClick() })
        Text(label, { fontSize: 12, color: Color.White })
    }
}

// Fixed panel height shared by the video and shader panels; 330 keeps the
// plasma canvas below the fold-free 660px content area (title + caption +
// buttons + row + plasma ≈ 640).
const PANEL_HEIGHT: int = 330

// One aspect-correct video panel. Reads the MutableStates passed as
// parameters (the sanctioned reactive pattern): the panel re-runs when the
// source swaps or the stream reports its coded size, and sizes itself to
// panelHeight * aspect — 16:9 (the BBB fixture) until the first frame.
// VideoView reads the painter state itself, so per-frame swaps re-run only
// the surface, not this panel.
@memo
function VideoPanel(video: MutableState<VideoViewState | undefined>, panelHeight: int): void {
    const current = video.value
    if (current !== undefined) {
        const frameWidth = current.frameWidth.value
        const frameHeight = current.frameHeight.value
        const aspect = frameWidth > 0 && frameHeight > 0
            ? frameWidth.toDouble() / frameHeight.toDouble()
            : 16.0 / 9.0
        Container({
            width: (panelHeight.toDouble() * aspect).toInt(),
            height: panelHeight,
        }) {
            VideoView(current)
        }
    } else {
        Container({
            width: (panelHeight.toDouble() * 16.0 / 9.0).toInt(),
            height: panelHeight,
        }) {
            Text("loading…", { fontSize: 12, color: Color.Gray })
        }
    }
}

@memo
export function TabVideo(): void {
    const state = remember(() => new VideoTabState())
    const plasmaCtrl = remember(() => createPlasmaController())
    const plasmaTouch = remember(() => new PlasmaTouchState())
    const plasmaWidth = rememberMutableState<number>(1)
    const plasmaHeight = rememberMutableState<number>(1)
    const avatarCtrl = remember(() => createAvatarController())

    // The video section owns at most one live VideoViewState; switching the
    // source closes the old one and swaps in a fresh state (load() is
    // once-per-state by design). Only ever mutated from event callbacks.
    const video = rememberMutableState<VideoViewState | undefined>(undefined)
    const sourceName = rememberMutableState<string>("(no source)")

    const loadSource = (path: string, name: string): void => {
        console.log(`[VideoTab] loadSource ${name}`)
        const previous = video.value
        video.value = undefined // detach from rendering before teardown
        if (previous !== undefined) {
            previous.close()
        }
        const fresh = new VideoViewState()
        video.value = fresh
        sourceName.value = name
        fresh.load(new FileVideoSource(path), true).then((ok: boolean): void => {
            console.log(`[VideoTab] load ${name} -> ${ok}`)
            if (ok) fresh.play()
        })
    }
    const seekBy = (deltaUs: long): void => {
        const current = video.value
        if (current === undefined) return
        const target = current.positionUs() + deltaUs
        const bounded: long = target < 0 ? 0 : (target > current.durationUs() ? current.durationUs() : target)
        current.seekTo(bounded)
    }

    Column({
        contentGap: 6,
    }) {
        Title("video")
        OnAppear((event: ComponentEvent) => {
            // Autoplay BBB (looping); a re-appear after the dispose below
            // has no live video, so it restarts cleanly. While a source is
            // already playing, extra appear events are ignored.
            console.log("[VideoTab] OnAppear")
            if (video.value === undefined) {
                loadSource(FIXTURE_BBB, "bigbuckbunny-av1-mp3.mp4")
            }
        })
        OnDispose((event: ComponentEvent) => {
            console.log("[VideoTab] OnDispose")
            const current = video.value
            if (current !== undefined) {
                current.close()
            }
            video.value = undefined
        })

        Text(`AV1 via libgav1 — ${sourceName.value}`, { fontSize: 12, color: Color.Gray })
        Row({ contentGap: 8 }) {
            // Source selectors (steel blue) vs transport controls (dark gray).
            VideoButton("IVF", Color.rgb(70, 130, 180), () => { loadSource(FIXTURE_IVF, "av1-320x180.ivf") })
            VideoButton("MP4", Color.rgb(70, 130, 180), () => { loadSource(FIXTURE_MP4, "av1-320x180.mp4") })
            VideoButton("BBB (audio)", Color.rgb(46, 160, 67), () => { loadSource(FIXTURE_BBB, "bigbuckbunny-av1-mp3.mp4") })
            VideoButton("play/pause", Color.rgb(58, 62, 68), () => { video.value?.toggle() })
            VideoButton("−5s", Color.rgb(58, 62, 68), () => { seekBy(-SEEK_STEP_US) })
            VideoButton("+5s", Color.rgb(58, 62, 68), () => { seekBy(SEEK_STEP_US) })
        }

        // BBB video and the avatar shader side by side, each at its own
        // aspect: the video panel sizes itself to the stream's coded size
        // inside VideoPanel (16:9 fallback until the first frame), the
        // shader canvas stays square. Both share the fixed panel height.
        Row({
            contentGap: 8,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
        }) {
            VideoPanel(video, PANEL_HEIGHT)
            ShaderCanvas(avatarCtrl, {
                width: PANEL_HEIGHT,
                height: PANEL_HEIGHT,
                backgroundColor: Color.Black,
            }, (timeSeconds: number) => {
                avatarCtrl.setUniform("iHandsUp", state.getHandsUpAmount(avatarCtrl.timeMs))
            }) {
                OnClick((event: PointerEvent) => {
                    state.triggerHandsUp(avatarCtrl.timeMs)
                })
            }
        }

        ShaderCanvas(plasmaCtrl, { height: 200, backgroundColor: Color.Black },
            (timeSeconds: number) => {
                plasmaTouch.applyToController(plasmaCtrl)
            }
        ) {
            OnResize((event: ComponentBoundsChangedEvent) => {
                plasmaWidth.value = event.width
                plasmaHeight.value = event.height
            })
            OnPointerDrag((event: PointerEvent) => {
                plasmaTouch.setMouse(
                    event.x.toDouble(),
                    event.y.toDouble(),
                    plasmaWidth.value,
                    plasmaHeight.value
                )
                event.consume()  // prevent drag from switching parent tabs
            })
        }
    }
}
