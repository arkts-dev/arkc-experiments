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

/**
 * Scene demo — declarative 3D integrated into the UI framework.
 *
 * Showcases:
 *   - model loading via the node DSL ([ModelNode], switchable at runtime —
 *     the memo system destroys and loads native assets on branch flip)
 *   - camera manipulation: drag to orbit, wheel to zoom, auto-rotate, FOV
 *   - lights as DSL nodes: a fixed sun plus a live-rebuilt accent light
 *     (intensity slider, color swatches)
 *   - framework integration: the rendered scene is a regular image leaf with
 *     surface effects (rounded corners, blur shadow, clipping), and normal
 *     fwk controls (buttons, sliders, containers) composite on top of it
 */

import { memo } from "arkui.incremental.runtime.annotations"
import { rememberDisposable, rememberMutableState, MutableState } from "arkui.incremental.runtime"
import {
    ApplicationContext,
    Alignment,
    Button,
    ButtonCornersType,
    ButtonSizeType,
    ButtonViewType,
    Color,
    HorizontalAlignment,
    Column,
    Container,
    OnClick,
    RoundedCorners,
    Row,
    SizePolicy,
    Slider,
    Text,
    TextAlignment,
    TextStyle,
    VerticalAlignment,
    DarkTheme,
    withTheme,
    ZStack,
    indents,
    rememberSliderState,
    shadowBlur,
    stroke,
} from "arktsx.ui"
import { FontStyle, Point, PointerEvent } from "arktsx.graphics"
import { Process } from "arktsx.io"
import { LightNode, ModelNode, SceneView, SceneViewState } from "./nodes"
import { OrbitCamera } from "./camera"
import { LightType, Position, Rotation, Scale } from "./types"
import { SceneDslDemoContent } from "./dslDemo"


// --- Models -----------------------------------------------------------------

enum DemoModel {
    FOX,
    HELMET,
}

enum SceneDemoTab {
    SCENE,
    DSL,
}

// On OHOS/Android the GLB models ship as bundled assets and are extracted at
// startup; the runtime glue points ARKUI3_ASSETS_DIR there. On desktop they
// are read straight from the checkout.
function modelPath(name: string): string {
    const assetsDir = Process.current().getEnv("ARKUI3_ASSETS_DIR")
    return assetsDir.length > 0 ? `${assetsDir}/models/${name}` : `assets/models/${name}`
}

const FOX_PATH = modelPath("Fox.glb")
const HELMET_PATH = modelPath("FlightHelmet.glb")

// The Fox asset is authored in centimeters (~90 units long); the helmet at
// real-world scale (~0.35 units tall). Per-model camera framing keeps both
// nicely composed.
const FOX_SCALE: float = 0.02f

function frameModel(model: DemoModel, camera: OrbitCamera, state: SceneViewState): void {
    // The helmet is small with dark materials and reads underexposed next to
    // the fox — give it a brighter ambient floor while framed.
    state.graph?.setEnvironmentIntensity(model === DemoModel.HELMET ? 45000.0f : 20000.0f)
    if (model === DemoModel.FOX) {
        camera.target = new Position(0.0f, 0.9f, 0.0f)
        camera.distance = 3.4f
        camera.pitch = 0.30f
    } else {
        camera.target = new Position(0.0f, 0.22f, 0.0f)
        camera.distance = 1.3f
        camera.pitch = 0.22f
    }
}

// --- Palette ------------------------------------------------------------------

const BG = Color.rgb(16, 17, 23)
const PANEL = Color.rgba(22, 24, 33, 216)
const CLEAR_R: float = 0.10f
const CLEAR_G: float = 0.11f
const CLEAR_B: float = 0.15f
const FG = Color.rgb(235, 238, 245)
const FG_DIM = Color.rgb(146, 150, 163)
const STROKE_FAINT = Color.rgba(255, 255, 255, 26)

// Accent-light swatches (applied live via the DSL).
const SWATCH_WARM_COLOR = Color.rgb(255, 180, 100)
const SWATCH_SKY_COLOR = Color.rgb(120, 180, 255)
const SWATCH_MAGENTA_COLOR = Color.rgb(240, 120, 200)
const SWATCH_WHITE_COLOR = Color.rgb(255, 255, 255)

// Static light rig values, hoisted so the node-DSL content doesn't allocate a
// fresh Position/Color on every re-run (which would dirty the memoized light
// nodes and re-apply all of them).
const KEY_LIGHT_COLOR = Color.rgb(255, 250, 240)
const KEY_LIGHT_DIRECTION = new Position(-0.4f, -0.85f, -0.35f)
const FILL_LIGHT_COLOR = Color.rgb(185, 208, 255)
const FILL_LIGHT_DIRECTION = new Position(0.6f, -0.5f, 0.55f)
const ACCENT_LIGHT_POSITION = new Position(1.8f, 2.4f, 1.4f)

const PANEL_CORNERS = RoundedCorners.dp(16)

// Fixed-width caption column so every panel row lines up.
@memo
function PanelLabel(text: string): void {
    Text(text, {
        fontSize: 10,
        color: FG_DIM,
        letterSpacing: 1.5,
        fontStyle: FontStyle.BOLD,
        width: 62,
        textAlign: TextAlignment.End,
    } as TextStyle)
}

@memo
function SwatchView(color: Color, selected: boolean, onTap: () => void): void {
    Container({
        width: 26,
        height: 26,
        widthPolicy: SizePolicy.Fixed,
        heightPolicy: SizePolicy.Fixed,
        color: color,
        corners: RoundedCorners.Circle,
        stroke: selected ? stroke(2, FG) : stroke(1, STROKE_FAINT),
    }) {
        // Click handled here, so the orbit gesture under the panel does not
        // also fire.
        OnClick((_e: PointerEvent) => onTap())
    }
}

// --- App ----------------------------------------------------------------------

@memo
export function SceneDemoApp(context: ApplicationContext): void {
    const tab = rememberMutableState<SceneDemoTab>(SceneDemoTab.SCENE)
    withTheme(DarkTheme, () => {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            color: BG,
        }) {
            // Tab bar — Scene is the imperative node DSL; Scene DSL renders a
            // scene authored as JSON.
            Row({
                heightPolicy: SizePolicy.Wrapped,
                widthPolicy: SizePolicy.Stretched,
                padding: indents(20, 12, 20, 0),
                contentGap: 8,
            }) {
                Button({
                    text: "Scene",
                    buttonCorners: ButtonCornersType.Full,
                    buttonView: tab.value === SceneDemoTab.SCENE ? ButtonViewType.Filled : ButtonViewType.Outlined,
                    backgroundColor: tab.value === SceneDemoTab.SCENE ? Color.rgb(86, 124, 198) : Color.rgb(46, 54, 70),
                    textStyle: { color: tab.value === SceneDemoTab.SCENE ? Color.White : FG } as TextStyle,
                    onClick: (_e: PointerEvent) => {
                        tab.value = SceneDemoTab.SCENE
                    },
                })
                Button({
                    text: "Scene DSL",
                    buttonCorners: ButtonCornersType.Full,
                    buttonView: tab.value === SceneDemoTab.DSL ? ButtonViewType.Filled : ButtonViewType.Outlined,
                    backgroundColor: tab.value === SceneDemoTab.DSL ? Color.rgb(86, 124, 198) : Color.rgb(46, 54, 70),
                    textStyle: { color: tab.value === SceneDemoTab.DSL ? Color.White : FG } as TextStyle,
                    onClick: (_e: PointerEvent) => {
                        tab.value = SceneDemoTab.DSL
                    },
                })
            }
            if (tab.value === SceneDemoTab.SCENE) {
                SceneDemoContent(context)
            } else {
                SceneDslDemoContent()
            }
        }
    })
}

@memo
function SceneDemoContent(context: ApplicationContext): void {
    const sceneState = rememberDisposable(
        (): SceneViewState => {
            const state = new SceneViewState(1280, 704)
            state.graph?.setClearColor(CLEAR_R, CLEAR_G, CLEAR_B, 1.0f)
            state.graph?.setEnvironmentIntensity(20000.0f)
            frameModel(DemoModel.FOX, state.camera, state)
            return state
        },
        (s?: SceneViewState): void => {
            s?.close()
        },
    )

    // UI-truth states (read in content lambdas, written from event handlers).
    const model = rememberMutableState<DemoModel>(DemoModel.FOX)
    const modelName = rememberMutableState<string>("Fox.glb")
    const accent = rememberMutableState<Color>(SWATCH_WARM_COLOR)
    const autoRotate = rememberMutableState<boolean>(true)
    const fov = rememberSliderState(45.0)
    const accentIntensity = rememberSliderState(600000.0)
    const status = rememberMutableState<string>("")
    const controls = rememberMutableState<boolean>(true)

    // Per-frame status readout (called from the render clock; reads plain
    // fields, no memo tracking).
    sceneState.onFrame = (): void => {
        const camera = sceneState.camera
        const yaw = (camera.yaw.toDouble() * 57.2957795).toInt() % 360
        const pitch = (camera.pitch.toDouble() * 57.2957795).toInt()
        const dist = (camera.distance.toDouble() * 10.0).toInt() / 10.0
        const text = `${modelName.value} · yaw ${yaw}° · pitch ${pitch}° · distance ${dist} · fov ${camera.fovY.toInt()}°`
        if (text !== status.value) {
            status.value = text
        }
    }

    const selectModel = (next: DemoModel): void => {
        if (model.value === next) return
        model.value = next
        const fox = next === DemoModel.FOX
        modelName.value = fox ? "Fox.glb" : "FlightHelmet.glb"
        frameModel(next, sceneState.camera, sceneState)
    }

    const resetCamera = (): void => {
        const camera = sceneState.camera
        camera.yaw = 0.0f
        frameModel(model.value, camera, sceneState)
    }

    const toggleAutoRotate = (): void => {
        autoRotate.value = !autoRotate.value
        sceneState.camera.autoRotate = autoRotate.value
    }

    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        color: BG,
    }) {
        // Header — hugs its content; the scene band below takes the rest.
        Row({
            heightPolicy: SizePolicy.Wrapped,
            widthPolicy: SizePolicy.Stretched,
            padding: indents(20, 14, 20, 10),
            contentGap: 12,
            contentVerticalAlignment: VerticalAlignment.Center,
        }) {
            Text("arktsx.scene", { fontSize: 17, color: FG, fontStyle: FontStyle.BOLD } as TextStyle)
            Text("declarative 3D · PBR · zero-copy composite", { fontSize: 12, color: FG_DIM } as TextStyle)
            Container({
                widthPolicy: SizePolicy.Wrapped,
                heightPolicy: SizePolicy.Wrapped,
                color: PANEL,
                corners: RoundedCorners.Circle,
                padding: indents(10, 4),
                stroke: stroke(1, STROKE_FAINT),
            }, () => {
                Text("Filament · OpenGL", { fontSize: 10, color: FG_DIM } as TextStyle)
            })
        }

        // Scene with overlays: the 3D view is a regular image leaf underneath
        // normal framework controls — everything composites in one tree.
        Container({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            flowWeight: 1,
            padding: indents(20, 0, 20, 16),
        }, () => {
            ZStack({
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                alignment: Alignment.Center,
            }, () => {
                // The 3D surface itself, with framework surface effects
                // (rounded corners + blur shadow + clipping) on the image.
                SceneView(sceneState, {
                    corners: RoundedCorners.dp(18),
                    shadow: shadowBlur(Point.create(0.0f, 14.0f), 32.0, Color.rgba(0, 0, 0, 150)),
                    clippable: true,
                }, () => {
                    // Scene DSL: a classic three-point rig — warm key from the
                    // upper front-left, cool fill from the back-right, plus a
                    // colored accent point light (panel-controlled).
                    LightNode(
                        LightType.DIRECTIONAL,
                        110000.0f,
                        KEY_LIGHT_COLOR,
                        Position.zero(),
                        KEY_LIGHT_DIRECTION,
                    )
                    LightNode(
                        LightType.DIRECTIONAL,
                        20000.0f,
                        FILL_LIGHT_COLOR,
                        Position.zero(),
                        FILL_LIGHT_DIRECTION,
                    )
                    LightNode(
                        LightType.POINT,
                        accentIntensity.value.toFloat(),
                        accent.value,
                        ACCENT_LIGHT_POSITION,
                    )
                    if (model.value === DemoModel.FOX) {
                        ModelNode(
                            FOX_PATH,
                            new Position(0.0f, 0.0f, 0.0f),
                            Rotation.fromYaw(0.4f),
                            Scale.uniform(FOX_SCALE),
                        )
                    } else {
                        ModelNode(
                            HELMET_PATH,
                            new Position(0.0f, 0.0f, 0.0f),
                            Rotation.identity(),
                        )
                    }
                })

                // Top-right status: what is loaded and where the camera is.
                // A box wrapper places its child by the CHILD's own alignment
                // (a ZStack applies one alignment to every child).
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    padding: indents(18),
                }, () => {
                    Container({
                        widthPolicy: SizePolicy.Wrapped,
                        heightPolicy: SizePolicy.Wrapped,
                        horizontalAlignment: HorizontalAlignment.End,
                        verticalAlignment: VerticalAlignment.Top,
                        color: PANEL,
                        corners: RoundedCorners.dp(10),
                        padding: indents(14, 10),
                        stroke: stroke(1, STROKE_FAINT),
                        shadow: shadowBlur(Point.create(0.0f, 4.0f), 12.0, Color.rgba(0, 0, 0, 100)),
                    }, () => {
                        Column({
                            contentGap: 2,
                            widthPolicy: SizePolicy.Wrapped,
                            heightPolicy: SizePolicy.Wrapped,
                        }, () => {
                            Text(modelName.value, {
                                fontSize: 13,
                                color: FG,
                                widthPolicy: SizePolicy.Wrapped,
                                heightPolicy: SizePolicy.Wrapped,
                            } as TextStyle)
                            Text(status.value, {
                                fontSize: 11,
                                color: FG_DIM,
                                widthPolicy: SizePolicy.Wrapped,
                                heightPolicy: SizePolicy.Wrapped,
                            } as TextStyle)
                        })
                    })
                })

                // Bottom-left control panel — shown on demand, so the scene owns
                // the whole surface by default.
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    padding: indents(18),
                }, () => {
                    if (controls.value) {
                        Container({
                            width: 430,
                            heightPolicy: SizePolicy.Wrapped,
                            horizontalAlignment: HorizontalAlignment.Start,
                            verticalAlignment: VerticalAlignment.Bottom,
                            color: PANEL,
                            corners: PANEL_CORNERS,
                            padding: indents(16),
                            stroke: stroke(1, STROKE_FAINT),
                            shadow: shadowBlur(Point.create(0.0f, 10.0f), 24.0, Color.rgba(0, 0, 0, 130)),
                        }, () => {
                            Column({
                                contentGap: 12,
                                widthPolicy: SizePolicy.Stretched,
                                heightPolicy: SizePolicy.Wrapped,
                            }, () => {
                                // Model
                                Row({
                                    contentGap: 12,
                                    contentVerticalAlignment: VerticalAlignment.Center,
                                    widthPolicy: SizePolicy.Stretched,
                                    heightPolicy: SizePolicy.Wrapped,
                                }, () => {
                                    PanelLabel("MODEL")
                                    Button({
                                        text: "Fox",
                                        buttonCorners: ButtonCornersType.Full,
                                        buttonView: model.value === DemoModel.FOX
                                            ? ButtonViewType.Filled
                                            : ButtonViewType.Outlined,
                                        backgroundColor: model.value === DemoModel.FOX
                                            ? Color.rgb(86, 124, 198)
                                            : Color.rgb(46, 54, 70),
                                        textStyle: { color: model.value === DemoModel.FOX ? Color.White : FG } as TextStyle,
                                        onClick: (_e: PointerEvent) => selectModel(DemoModel.FOX),
                                    })
                                    Button({
                                        text: "Flight helmet",
                                        buttonCorners: ButtonCornersType.Full,
                                        buttonView: model.value === DemoModel.HELMET
                                            ? ButtonViewType.Filled
                                            : ButtonViewType.Outlined,
                                        backgroundColor: model.value === DemoModel.HELMET
                                            ? Color.rgb(86, 124, 198)
                                            : Color.rgb(46, 54, 70),
                                        textStyle: { color: model.value === DemoModel.HELMET ? Color.White : FG } as TextStyle,
                                        onClick: (_e: PointerEvent) => selectModel(DemoModel.HELMET),
                                    })
                                })
                                // Camera
                                Row({
                                    contentGap: 12,
                                    contentVerticalAlignment: VerticalAlignment.Center,
                                    widthPolicy: SizePolicy.Stretched,
                                    heightPolicy: SizePolicy.Wrapped,
                                }, () => {
                                    PanelLabel("CAMERA")
                                    Button({
                                        text: autoRotate.value ? "Rotate on" : "Rotate off",
                                        buttonCorners: ButtonCornersType.Full,
                                        buttonView: ButtonViewType.Outlined,
                                        backgroundColor: Color.rgb(46, 54, 70),
                                        textStyle: { color: FG } as TextStyle,
                                        onClick: (_e: PointerEvent) => toggleAutoRotate(),
                                    })
                                    Button({
                                        text: "Reset view",
                                        buttonCorners: ButtonCornersType.Full,
                                        buttonView: ButtonViewType.Outlined,
                                        backgroundColor: Color.rgb(46, 54, 70),
                                        textStyle: { color: FG } as TextStyle,
                                        onClick: (_e: PointerEvent) => resetCamera(),
                                    })
                                })
                                // Field of view
                                Row({
                                    contentGap: 12,
                                    contentVerticalAlignment: VerticalAlignment.Center,
                                    widthPolicy: SizePolicy.Stretched,
                                    heightPolicy: SizePolicy.Wrapped,
                                }, () => {
                                    PanelLabel("FOV")
                                    Slider(fov, {
                                        start: 20,
                                        end: 90,
                                        step: 1,
                                        width: 236,
                                        showTips: true,
                                        onValueChanged: (v) => sceneState.setFov(v.toFloat()),
                                    })
                                    Text(`${fov.value.toInt()}°`, {
                                        fontSize: 12,
                                        color: FG,
                                        widthPolicy: SizePolicy.Wrapped,
                                        heightPolicy: SizePolicy.Wrapped,
                                    } as TextStyle)
                                })
                                // Accent light
                                Row({
                                    contentGap: 12,
                                    contentVerticalAlignment: VerticalAlignment.Center,
                                    widthPolicy: SizePolicy.Stretched,
                                    heightPolicy: SizePolicy.Wrapped,
                                }, () => {
                                    PanelLabel("LIGHT")
                                    SwatchView(
                                        SWATCH_WARM_COLOR,
                                        accent.value === SWATCH_WARM_COLOR,
                                        (): void => {
                                            accent.value = SWATCH_WARM_COLOR
                                        },
                                    )
                                    SwatchView(
                                        SWATCH_SKY_COLOR,
                                        accent.value === SWATCH_SKY_COLOR,
                                        (): void => {
                                            accent.value = SWATCH_SKY_COLOR
                                        },
                                    )
                                    SwatchView(
                                        SWATCH_MAGENTA_COLOR,
                                        accent.value === SWATCH_MAGENTA_COLOR,
                                        (): void => {
                                            accent.value = SWATCH_MAGENTA_COLOR
                                        },
                                    )
                                    SwatchView(
                                        SWATCH_WHITE_COLOR,
                                        accent.value === SWATCH_WHITE_COLOR,
                                        (): void => {
                                            accent.value = SWATCH_WHITE_COLOR
                                        },
                                    )
                                    Slider(accentIntensity, {
                                        start: 0,
                                        end: 3000000,
                                        step: 1000,
                                        width: 130,
                                        onValueChanged: (_v): void => {
                                            // value read live by the accent LightNode
                                        },
                                    })
                                })
                                Text("drag to orbit · wheel to zoom", {
                                    fontSize: 11,
                                    color: Color.rgb(120, 124, 138),
                                    widthPolicy: SizePolicy.Wrapped,
                                    heightPolicy: SizePolicy.Wrapped,
                                } as TextStyle)
                            })
                        })
                    }
                })

                // Bottom-right: the panel toggle, always reachable.
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    padding: indents(18),
                }, () => {
                    Button({
                        text: controls.value ? "Hide controls" : "Controls",
                        buttonCorners: ButtonCornersType.Full,
                        buttonView: ButtonViewType.Filled,
                        backgroundColor: Color.rgb(86, 124, 198),
                        textStyle: { color: Color.White } as TextStyle,
                        horizontalAlignment: HorizontalAlignment.End,
                        verticalAlignment: VerticalAlignment.Bottom,
                        onClick: (_e: PointerEvent) => {
                            controls.value = !controls.value
                        },
                    })
                })
            })
        })

        // Status bar
        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            padding: indents(20, 0, 20, 12),
            contentGap: 16,
        }, () => {
            Text(status.value, { fontSize: 11, color: FG_DIM } as TextStyle)
        })
        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            padding: indents(20, 0, 20, 14),
        }, () => {
            Text("drag to orbit · wheel to zoom · switch models, lights and FOV live", {
                fontSize: 11,
                color: Color.rgb(96, 100, 112),
            } as TextStyle)
        })
    }
}
