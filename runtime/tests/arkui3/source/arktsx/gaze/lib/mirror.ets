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

// Avatar mirror: the camera watches you and the shader avatar repeats what
// it sees — blinks/winks close the matching eye(s), eye movement drives the
// pupils, head pose turns and squashes the head, face position offsets the
// head. Nods/shakes (down or up) are acknowledged with a haptic tick: the
// mirrored head motion IS the gesture — no whole-body animation is fired on
// top of it.
//
// Run (from this package):
//   npm run mirror:all
//
// No mirroring: signals are applied in raw camera space — the avatar turns
// the way the camera sees it, not the way a bathroom mirror would. One
// constant (MIRROR_X_FLIP) still controls any X flip, should one ever be
// wanted — flip it there, nowhere else.
//
// Haptics close the loop physically: mirrored nods/shakes tick back
// (GESTURE_END), toggles confirm (SELECTION_CHANGED), and the "calm pulse"
// toggle runs a ~60 BPM lub-dub heartbeat mask on a native repeat loop —
// the fixed-tempo seed of the arousal-regulated version (rPPG heart rate +
// blink/restlessness proxies) planned as a follow-up.

import { memo } from 'arkui.incremental.runtime.annotations'
import { remember, rememberMutableState } from 'arkui.incremental.runtime'
import {
    AmbientWindow, AppEntryLauncher, ApplicationContext, ApplicationEntry, applicationEntry, ApplicationOptions, Button, ButtonCornersType, ButtonSizeType,
    ButtonViewType, Color, Column, ComponentEvent, HapticCenter, HapticScene, OnDispose, Row,
    RunApplication, SizePolicy, Text, UserView, ambientHapticCenter, getGraspProxyEnv, indents,
} from 'arktsx.ui'
import { Libc } from 'arktsx.libc'
import { Process } from 'arktsx.io'
import {
    GazeController, GazeEvent, GazeFrame, GazeMode, GazeOptions, OnGazeFrame, OnGlobalNod,
    OnGlobalNodUp, OnGlobalShakeLeft, OnGlobalShakeRight, OnGlobalSmile, SmileGazeEvent,
    StartGaze, StopGaze,
} from 'arktsx.gaze'
import {
    AvatarBehaviorController, AvatarBehaviorState, AvatarColorScheme, IDLE_PLAYING,
    AntennaBall, ArmsSimple, BodyRound, ChestCore, Eyebrows, EyesGaze, GroundGlow,
    HeadCircle, HeadGlow, Mouth, Neck, NoseDot, ParticleOrbit, ShaderCanvas, SpaceBackground,
} from 'arktsx.video'

// ---------------------------------------------------------------------------
// Mapping constants — CV signal -> avatar input. All signs route through
// MIRROR_X_FLIP; gains/clamps keep the springs in a pleasant range.
// ---------------------------------------------------------------------------

// X flip for gaze X, head yaw, and head offset X. 1.0 = no flip (raw camera
// space); -1.0 would give bathroom-mirror behavior.
const MIRROR_X_FLIP: float = 1.0f

// Gaze point [0,1] -> pupil direction [-1,1] (clamped).
// Head pose -> 2.5D turn (radians; SKSL re-clamps at 0.4). The geometric
// tracker's yaw is conservative (a comfortable turn reads ~0.1-0.15), so the
// gains push it into a clearly visible range.
const HEAD_YAW_GAIN: float = 2.6f
const HEAD_YAW_CLAMP: float = 0.35f
// Tracker reports ~0.55 pitch for a level face; chin down = smaller pitch.
// Avatar pitch is positive = chin down, hence (baseline - pitch).
const HEAD_PITCH_GAIN: float = 3.0f
const HEAD_PITCH_CLAMP: float = 0.30f
const HEAD_PITCH_LEVEL: float = 0.55f
// Resting pose jitter dead zone: baseline-relative deltas below these read as
// zero so the avatar's head does not wander with tracker noise.
const HEAD_YAW_DEADZONE: float = 0.02f
const HEAD_PITCH_DEADZONE: float = 0.015f

// Face-box center vs frame center -> head offset (shader units).
const HEAD_OFFSET_X_GAIN: float = 0.12f
const HEAD_OFFSET_X_CLAMP: float = 0.04f
const HEAD_OFFSET_Y_GAIN: float = 0.10f
const HEAD_OFFSET_Y_CLAMP: float = 0.03f

// Gesture accent: a detected nod/shake fires a driver-side head impulse in
// the gesture's direction. It lives in the avatar driver's 60 Hz fixed-step
// loop, not the camera path: the posture springs are tuned for smooth
// mirroring (stiffness 6) and low-pass a 300 ms nod into nothing at the
// ~10 fps camera cadence, while the accent lands instantly and decays over
// ~0.35 s, reading as a deliberate snap on top of the mirrored motion.
const ACCENT_YAW: float = 0.35f
const ACCENT_PITCH: float = 0.35f
const ACCENT_PITCH_UP: float = 0.30f

// Wink accent thresholds on the per-eye openness states: one eye clearly shut
// while the other clearly open. The gap between them absorbs the facial
// co-activation that dips the open eye during a wink (the same asymmetry the
// tracker's blink/wink classifier uses). A blink trips neither condition.
const WINK_CLOSED: float = 0.3f
const WINK_OPEN: float = 0.55f
// Head-stability gate for the wink accent: a hard head turn squints the far
// eye's measured openness to ~0 (observed at yaw 0.33 rad → openness 0.0) and
// would otherwise fire a spurious wink hold — the same foreshortening lesson
// as the smile gate in the tracker.
const WINK_HEAD_YAW_GATE: float = 0.15f
const WINK_HEAD_PITCH_GATE: float = 0.12f

// Adaptive head-pose baseline: fast while warming up, then slow enough that a
// held head turn stays visible for seconds (a true mirror must not "adopt" the
// new posture within a second). Updated only while the eyes are open so blinks
// and nods do not drag it.
const BASELINE_ALPHA: float = 0.012f
const BASELINE_ALPHA_FAST: float = 0.3f
const BASELINE_WARMUP: int = 10
const BASELINE_GATE_OPENNESS: float = 0.6f
// Post-warmup deviation rejection: once the resting pose is known, samples far
// from it do NOT drag the baseline — a held turn or nod keeps its mirrored
// delta instead of decaying back to zero within seconds (the same trick the
// tracker's gesture baseline uses).
const BASELINE_YAW_GATE: float = 0.06f
const BASELINE_PITCH_GATE: float = 0.05f
// ...but rejection without re-acquisition deadlocks: a baseline poisoned by a
// garbage frame (e.g. the dark auto-exposure frames right after a camera
// stream restart) stays > gate away from the real pose forever and the avatar
// pins at the clamp. A deviation sustained this many frames is a new resting
// posture — adopt it wholesale.
const BASELINE_READOPT_FRAMES: int = 45

// Calm heartbeat mask: lub(30ms) - dub(25ms) inside a 1000ms period = 60 BPM.
// Played as a native repeat loop (repeat = 0) — no timers involved.
const HEARTBEAT_PATTERN: int[] = [30, 70, 25, 875]
const HEARTBEAT_AMPLITUDE: float = 0.35f

function clampf(value: float, low: float, high: float): float {
    if (value < low) return low
    if (value > high) return high
    return value
}

function modeLabel(mode: GazeMode): string {
    if (mode === GazeMode.GEOMETRIC) return "geometric"
    if (mode === GazeMode.NEURAL) return "neural"
    return "iris"
}

// ---------------------------------------------------------------------------
// Mirror state helpers (plain classes held in remember() — no module state)
// ---------------------------------------------------------------------------

/** Slow adaptive "natural posture" the head pose is measured against. */
class HeadBaseline {
    yaw: float = 0.0f
    pitch: float = HEAD_PITCH_LEVEL
    private warmup: int = 0
    // Re-acquisition bookkeeping: running average of the currently rejected
    // pose and how long the rejection has lasted (see BASELINE_READOPT_FRAMES).
    private rejected: int = 0
    private pendingYaw: float = 0.0f
    private pendingPitch: float = HEAD_PITCH_LEVEL

    update(yaw: float, pitch: float, eyesOpen: boolean): void {
        if (!eyesOpen) return
        const alpha = this.warmup < BASELINE_WARMUP ? BASELINE_ALPHA_FAST : BASELINE_ALPHA
        if (this.warmup >= BASELINE_WARMUP) {
            // Deviation rejection: a deliberately held pose must not become the
            // new "resting" reference, or the avatar adopts it and relaxes.
            const deltaYaw = Math.abs(yaw - this.yaw)
            const deltaPitch = Math.abs(pitch - this.pitch)
            if (deltaYaw > BASELINE_YAW_GATE || deltaPitch > BASELINE_PITCH_GATE) {
                // A short excursion (turn, nod) keeps its mirrored delta; a
                // sustained one is either a genuinely new posture or a
                // poisoned baseline — track it and adopt when it persists.
                this.pendingYaw += (yaw - this.pendingYaw) * BASELINE_ALPHA_FAST
                this.pendingPitch += (pitch - this.pendingPitch) * BASELINE_ALPHA_FAST
                this.rejected++
                if (this.rejected >= BASELINE_READOPT_FRAMES) {
                    this.yaw = this.pendingYaw
                    this.pitch = this.pendingPitch
                    this.rejected = 0
                }
                return
            }
            this.rejected = 0
        }
        this.yaw += (yaw - this.yaw) * alpha
        this.pitch += (pitch - this.pitch) * alpha
        this.warmup++
    }
}

/** Current avatar head-motion inputs, spring-smoothed by the avatar driver. */
class MirrorDrive {
    yaw: float = 0.0f
    pitch: float = 0.0f
    offsetX: float = 0.0f
    offsetY: float = 0.0f
    gazeX: float = 0.0f
    gazeY: float = 0.0f

    reset(): void {
        this.yaw = 0.0f
        this.pitch = 0.0f
        this.offsetX = 0.0f
        this.offsetY = 0.0f
    }

    apply(avatar: AvatarBehaviorController): void {
        avatar.setHeadMotion(
            clampf(this.yaw, -0.4f, 0.4f).toDouble(),
            clampf(this.pitch, -0.4f, 0.4f).toDouble(),
            this.offsetX.toDouble(), this.offsetY.toDouble())
    }
}

function buildMirrorAvatar(): AvatarBehaviorController {
    const avatar = AvatarBehaviorController.fromBuilder(
        IDLE_PLAYING,
        AvatarColorScheme.ROBOT_BLUE,
        [SpaceBackground, HeadCircle, Eyebrows, EyesGaze, NoseDot, Mouth, BodyRound, ChestCore, Neck, ArmsSimple, AntennaBall],
        [GroundGlow, ParticleOrbit, HeadGlow],
        true, true, false, true)
    avatar.setBehaviorState(AvatarBehaviorState.MIRROR)
    return avatar
}

/** Start/stop the calm heartbeat mask on the raw vibrator (scene haptics go
 *  through the center; a continuous physiological pulse is the documented
 *  escape-hatch use of raw()). */
function setCalmPulse(center: HapticCenter | undefined, on: boolean): void {
    if (center === undefined) return
    const device = center.raw()
    if (on) {
        if (device.hasAmplitudeControl()) device.setAmplitude(HEARTBEAT_AMPLITUDE)
        device.vibratePattern(HEARTBEAT_PATTERN, 0)
    } else {
        device.stop()
    }
}

// ---------------------------------------------------------------------------
// HUD
// ---------------------------------------------------------------------------

// Leaf memo: reads the per-frame controller states (faceBox, eyeOpenness,
// mouthSmile) here, NOT in MirrorApp's scope — reading them in the root memo
// would re-run the whole app body (ShaderCanvas, buttons, everything) on every
// processed camera frame. Only this status line re-renders.
@memo
function MirrorStatusText(controller: GazeController, cameraOk: boolean, drive: MirrorDrive): void {
    let status: string
    if (!cameraOk) {
        status = "camera unavailable - avatar idles"
    } else if (controller.faceBox.value === undefined) {
        status = "tracking - keep your face in frame"
    } else {
        const yawDeg = Math.round(drive.yaw.toDouble() * 57.2958).toInt()
        const pitchDeg = Math.round(drive.pitch.toDouble() * 57.2958).toInt()
        const eyes = Math.round(controller.eyeOpenness.value.toDouble() * 100.0).toInt()
        const smile = Math.round(controller.mouthSmile.value.toDouble() * 100.0).toInt()
        status = "mirror - yaw " + yawDeg.toString() + " deg, pitch " + pitchDeg.toString()
            + " deg, eyes " + eyes.toString() + "%, smile " + smile.toString() + "%"
    }
    Text(status, {
        fontSize: 11,
        color: Color.White.withAlpha(170),
        oneline: true,
    })
}

// ---------------------------------------------------------------------------
// App
// ---------------------------------------------------------------------------

@memo
function MirrorApp(context: ApplicationContext): void {
    const window = AmbientWindow()
    // On Android and OHOS the ncnn models ship as bundled assets (APK assets /
    // rawfile assets.zip) and are extracted to the app's files dir at startup;
    // the runtime glue points ARKUI3_ASSETS_DIR there. On desktop they are
    // read straight from the checkout.
    const assetsDir = Process.current().getEnv("ARKUI3_ASSETS_DIR")
    const modelDir = assetsDir !== undefined && assetsDir.length > 0 ? assetsDir + "/models" : "../cv/models"
    const controller = remember(() => StartGaze(
        // frameStride 1: the worker's busy-flag self-throttles to the actual
        // inference rate (~60 ms/frame), which is twice the cadence the
        // default stride 4 allows (one try per 132 ms poll window) — the
        // mirror's responsiveness is stride-bound otherwise. Diagnostics
        // (gesture/smile events, per-second pose dump, perf lines) are off by
        // default; set ARKUI3_GAZE_DEBUG=1 while tuning the mirror.
        new GazeOptions("", GazeMode.IRIS, 640, 480, modelDir,
            Process.current().getEnv("ARKUI3_GAZE_DEBUG") === "1", 1), window))
    const avatar = remember(() => buildMirrorAvatar())
    const baseline = remember(() => new HeadBaseline())
    const drive = remember(() => new MirrorDrive())
    // Start the camera as part of the same one-time init: start() defers its
    // poll loop via scheduleCallback, so nothing runs before this render
    // finishes. cameraOk is a plain value — it never changes afterwards.
    // Wink sides resolve as seen on screen (selfie-mirror).
    const cameraOk = remember(() => {
        controller.setMirrored(false)
        return controller.start()
    })
    const mirrored = rememberMutableState<boolean>(false)
    const calmPulse = rememberMutableState<boolean>(false)
    const haptics = ambientHapticCenter()

    Column({
        color: Color.Black,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        OnDispose((_event: ComponentEvent) => {
            setCalmPulse(haptics, false)
            StopGaze(controller)
        })

        // The mirror tick: every processed camera frame drives the avatar from
        // one handler on the controller's UI-thread dispatch path — the same
        // delivery the gesture events below use. No state subscriptions.
        OnGazeFrame(controller, (frame: GazeFrame): void => {
            const box = frame.faceBox
            if (box === undefined) {
                // No face -> relax everything to neutral.
                avatar.setGazeDirection(0.0, 0.0)
                avatar.setEyeOpenness(0.7)
                avatar.setMouth(0.0, 0.0)
                drive.reset()
                drive.apply(avatar)
                return
            }
            // Blinks/winks -> per-eye openness (tracker-normalized against
            // adaptive EAR baselines), so a wink closes exactly the matching
            // avatar eye.
            avatar.setEyesOpenness(frame.eyeOpennessLeft.toDouble(), frame.eyeOpennessRight.toDouble())
            // Smile -> mouth curve: mouth-corner spread vs the resting
            // baseline, mapped to the preset range (HAPPY peaks at 0.8).
            avatar.setMouth(frame.mouthSmile.toDouble() * 0.8, 0.0)
            // Eye movement -> pupils (gaze point in [0,1] frame space).
            const point = frame.gazePoint
            if (point !== undefined) {
                const gazeX = clampf((point.x - 0.5f) * 2.0f * MIRROR_X_FLIP, -1.0f, 1.0f)
                const gazeY = clampf((0.5f - point.y) * 2.0f, -1.0f, 1.0f)
                drive.gazeX = gazeX
                drive.gazeY = gazeY
                avatar.setGazeDirection(gazeX.toDouble(), gazeY.toDouble())
            }
            // Head yaw/pitch -> 2.5D head turn, measured against the posture
            // baseline (updated only while the eyes are open, so blinks and
            // nods do not drag it).
            baseline.update(frame.headYaw, frame.headPitch, frame.eyeOpenness > BASELINE_GATE_OPENNESS)
            const deltaYaw = frame.headYaw - baseline.yaw
            drive.yaw = Math.abs(deltaYaw) < HEAD_YAW_DEADZONE
                ? 0.0f
                : clampf(deltaYaw * HEAD_YAW_GAIN * MIRROR_X_FLIP, -HEAD_YAW_CLAMP, HEAD_YAW_CLAMP)
            const deltaPitch = baseline.pitch - frame.headPitch
            drive.pitch = Math.abs(deltaPitch) < HEAD_PITCH_DEADZONE
                ? 0.0f
                : clampf(deltaPitch * HEAD_PITCH_GAIN, -HEAD_PITCH_CLAMP, HEAD_PITCH_CLAMP)
            // A wink is only 2–3 CV samples at camera cadence — too few for
            // the spring to read as deliberate — so also pin the winking eye
            // shut for a short driver-side hold while the asymmetry lasts.
            // Gated on head stability: a hard turn squints the far eye toward
            // zero openness and would fire a spurious hold.
            if (Math.abs(deltaYaw) < WINK_HEAD_YAW_GATE && Math.abs(deltaPitch) < WINK_HEAD_PITCH_GATE) {
                if (frame.eyeOpennessLeft < WINK_CLOSED && frame.eyeOpennessRight > WINK_OPEN) {
                    avatar.setWinkAccent(-1.0)
                } else if (frame.eyeOpennessRight < WINK_CLOSED && frame.eyeOpennessLeft > WINK_OPEN) {
                    avatar.setWinkAccent(1.0)
                }
            }
            // Face position -> head offset (face-box center vs frame center).
            const frameWidth = Math.max(frame.imageWidth, 1.0f).toFloat()
            const frameHeight = Math.max(frame.imageHeight, 1.0f).toFloat()
            const centerX = (box.x + box.width * 0.5f) / frameWidth
            const centerY = (box.y + box.height * 0.5f) / frameHeight
            drive.offsetX = clampf(
                (centerX - 0.5f) * HEAD_OFFSET_X_GAIN * MIRROR_X_FLIP,
                -HEAD_OFFSET_X_CLAMP, HEAD_OFFSET_X_CLAMP)
            drive.offsetY = clampf(
                (0.5f - centerY) * HEAD_OFFSET_Y_GAIN,
                -HEAD_OFFSET_Y_CLAMP, HEAD_OFFSET_Y_CLAMP)
            drive.apply(avatar)
        })

        // Nods (down or up — people lead either way) and shakes are visible
        // as the mirrored head motion plus a crisp driver-side accent in the
        // gesture's direction (see ACCENT_* above for why it lives in the
        // driver). The light haptic tick is the device acknowledging it felt
        // you. No whole-body gesture fires on top: the SHAKE gesture spins
        // the entire avatar, which reads wrong.
        OnGlobalNod(controller, (_event: GazeEvent) => {
            avatar.setGestureAccent(0.0, ACCENT_PITCH.toDouble())
            haptics?.trigger(HapticScene.GESTURE_END)
        })
        OnGlobalNodUp(controller, (_event: GazeEvent) => {
            avatar.setGestureAccent(0.0, (-ACCENT_PITCH_UP).toDouble())
            haptics?.trigger(HapticScene.GESTURE_END)
        })
        OnGlobalShakeLeft(controller, (_event: GazeEvent) => {
            avatar.setGestureAccent((-ACCENT_YAW).toDouble(), 0.0)
            haptics?.trigger(HapticScene.GESTURE_END)
        })
        OnGlobalShakeRight(controller, (_event: GazeEvent) => {
            avatar.setGestureAccent(ACCENT_YAW.toDouble(), 0.0)
            haptics?.trigger(HapticScene.GESTURE_END)
        })

        // A smile is already mirrored continuously (the mouth curves as the
        // user's does); the event just adds the acknowledgment tick.
        OnGlobalSmile(controller, (_event: SmileGazeEvent) => {
            haptics?.trigger(HapticScene.GESTURE_END)
        })

        ShaderCanvas(avatar.controller, {
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            backgroundColor: Color.Black,
        }, (timeSeconds: number) => {
            avatar.update((timeSeconds * 1000.0).toLong())
        })

        MirrorStatusText(controller, cameraOk, drive)

        Row({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Wrapped,
            color: Color.Black.withAlpha(40),
            contentGap: 10,
            padding: indents(10, 12, 10, 12),
        }) {
            Button({
                text: "Mirror: " + (mirrored.value ? "on" : "off"),
                widthPolicy: SizePolicy.Wrapped,
                padding: indents(14, 5, 14, 5),
                buttonCorners: ButtonCornersType.Rounded,
                buttonView: ButtonViewType.Filled,
                buttonSize: ButtonSizeType.Small,
                textStyle: { fontSize: 13 },
                onClick: () => {
                    mirrored.value = !mirrored.value
                    controller.setMirrored(mirrored.value)
                    haptics?.trigger(HapticScene.SELECTION_CHANGED)
                },
            })
            Button({
                text: "Calm pulse: " + (calmPulse.value ? "on" : "off"),
                widthPolicy: SizePolicy.Wrapped,
                padding: indents(14, 5, 14, 5),
                buttonCorners: ButtonCornersType.Rounded,
                buttonView: ButtonViewType.Filled,
                buttonSize: ButtonSizeType.Small,
                textStyle: { fontSize: 13 },
                onClick: () => {
                    calmPulse.value = !calmPulse.value
                    haptics?.trigger(HapticScene.SELECTION_CHANGED)
                    setCalmPulse(haptics, calmPulse.value)
                },
            })
            Button({
                text: "Mode: " + modeLabel(controller.mode.value),
                widthPolicy: SizePolicy.Wrapped,
                padding: indents(14, 5, 14, 5),
                buttonCorners: ButtonCornersType.Rounded,
                buttonView: ButtonViewType.Filled,
                buttonSize: ButtonSizeType.Small,
                textStyle: { fontSize: 13 },
                onClick: () => {
                    controller.switchMode()
                    haptics?.trigger(HapticScene.TAP_SECONDARY)
                },
            })
        }
    }
}

// ---------------------------------------------------------------------------
// Entry point
// ---------------------------------------------------------------------------

// Shared by the desktop entry (RunApplication) and the native launcher's
// UserView (Android/OHOS) — same pattern as the demo's demoOptions().
function mirrorOptions(width: int, height: int): ApplicationOptions {
    return {
        appTitle: "Avatar Mirror",
        frameWidth: width,
        frameHeight: height,
        enableDebug: false,
        graspUrl: getGraspProxyEnv(),
        onDeinitApp: () => {
            Libc.exit(0)
        },
    }
}

export function main(): void {
    Libc.initCrashHandlers()
    RunApplication(MirrorApp, mirrorOptions(480, 800))
}

// Native launcher entry (Android/OHOS): the platform runtime resolves
// `arktsx.gaze.mirror.MirrorLauncher` from the bundled abc and
// calls the static start(width, height) / enter() / stop() methods inherited
// from AppEntryLauncher.
export class MirrorLauncher extends AppEntryLauncher {
    static start(width: long, height: long, userData: string): void {
        Libc.initCrashHandlers()
        AppEntryLauncher.start(new MirrorUserView(width, height), userData)
    }
}

export class MirrorUserView extends UserView {
    private readonly width: long
    private readonly height: long

    constructor(width: long, height: long) {
        super()
        this.width = width
        this.height = height
    }

    getApp(): ApplicationEntry {
        return applicationEntry(MirrorApp)
    }

    getOptions(): ApplicationOptions {
        return mirrorOptions(this.width.toInt(), this.height.toInt())
    }
}
