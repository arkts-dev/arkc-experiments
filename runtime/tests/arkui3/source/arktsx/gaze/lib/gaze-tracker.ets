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

import { MutableState, mutableState, scheduleCallback } from 'arkui.incremental.runtime'
import { DirectBuffer } from 'arktsx.io'
import { EyeTracker, GazeDetector, IrisTracker, FaceBox, Point2D } from 'arktsx.cv'

import { GazeMode, WinkSide, WinkEvent, HeadGesture, HeadEvent, SmileEvent } from './types'

const GAZE_PARAM = "l2cs_gaze360_resnet50.param"
const GAZE_BIN = "l2cs_gaze360_resnet50.bin"
const IRIS_PARAM = "iris_landmark.param"
const IRIS_BIN = "iris_landmark.bin"

const GAZE_YAW_HALF_FOV: float = 30.0f
const GAZE_PITCH_HALF_FOV: float = 25.0f
const IRIS_GAIN: float = 2.5f
const GAZE_SMOOTHING: float = 0.3f
// "Spot of gaze" sizing. The reported point is noisy, so the tracker also
// reports a disc radius (normalized): a floor so targeting is never a single
// point, grown by how much the raw estimate is jittering, and grown again when
// model confidence is low.
const GAZE_RADIUS_MIN: float = 0.04f
const GAZE_RADIUS_MAX: float = 0.25f
const GAZE_RADIUS_MOTION_GAIN: float = 1.2f
const GAZE_RADIUS_MOTION_ALPHA: float = 0.3f
const GAZE_RADIUS_CONFIDENCE_GAIN: float = 0.10f
// How much the geometric head-pose pitch contributes to the iris vertical
// estimate. Head pose is coarse but unambiguous about up/down; the iris is fine
// but ambiguous. Equal blend, tunable up if vertical still feels dead.
const GAZE_VERTICAL_HEAD_WEIGHT: float = 0.8f
// Eye-open baselines vary per person and with head pose/lighting, and the EAR
// measurement is noisy (an open eye routinely dips from ~0.35 to ~0.20 between
// frames). A fixed close threshold therefore fires on random single-frame dips —
// "sometimes works". Instead each eye is classified against its own rolling
// open-EAR baseline: closed when it falls below a fraction of that baseline.
//
// The baseline is a running mean of recent samples that are themselves clearly
// open (above EAR_MIN_OPEN), so winks never contaminate it. EAR_FLOOR is a hard
// absolute cutoff used until the baseline warms up and as a backstop, so a
// genuinely closed eye can never read as open.
const EAR_FLOOR: float = 0.18f
const EAR_MIN_OPEN: float = 0.20f
const EAR_CLOSE_RATIO: float = 0.60f
// Continuous-openness remap window for avatar mirroring: EAR/baseline ratios at
// or below OPENNESS_REMAP_LOW map to fully closed (0.0), ratios at or above
// OPENNESS_REMAP_LOW + OPENNESS_REMAP_SPAN map to fully open (1.0). The low end
// sits below EAR_CLOSE_RATIO so a classified-closed eye still shows a slit
// instead of snapping shut.
const OPENNESS_REMAP_LOW: float = 0.45f
const OPENNESS_REMAP_SPAN: float = 0.55f
// Samples over which the open baseline is averaged (~1 s at 5 Hz).
const EAR_BASELINE_WINDOW: int = 5
// A gesture must show at least this many closed samples to count. Kept at 1:
// the sampled frame rate (~5 Hz) means a natural wink is shut for a single
// sample only — 2 rejected every real wink ("too few closed samples: 1"). Noise
// rejection now comes from the adaptive baseline + duration bounds + refractory
// window, not from a sample-count gate.
const WINK_MIN_CLOSED_SAMPLES: int = 1
// Duration bounds for the closed phase. Below MIN it is noise; above MAX the
// user is resting their eyes or looking away, not gesturing.
const WINK_MIN_MS: long = 120
const WINK_MAX_MS: long = 2000
// Ignore a new gesture starting within this window of the last emit, so one
// slow reopen does not produce a second event.
const WINK_REFRACTORY_MS: long = 400
const CALIBRATION_SAMPLES_PER_TARGET: int = 20
const CALIBRATION_TARGET_COUNT: int = 5
// Head-gesture (nod/shake) detection from the geometric head-pose angles. A nod
// is a pitch excursion below the resting baseline, a shake a yaw excursion that
// reverses direction. Each uses a per-axis rolling baseline so it adapts to how
// the user holds their head.
const HEAD_BASELINE_WINDOW: int = 5
const HEAD_NOD_PITCH: float = 0.05f
const HEAD_SHAKE_YAW: float = 0.06f
const HEAD_MIN_MS: long = 180
const HEAD_MAX_MS: long = 2500
const HEAD_REFRACTORY_MS: long = 500
// Re-acquisition: the deviation rejection above would otherwise deadlock — a
// baseline poisoned mid-gesture (or by a genuinely changed resting pose)
// stays rejected from the truth forever, silently disabling nod/shake
// detection and the smile stability gate. After this many consecutive
// rejected samples (~3 s at the mirror's cadence), the window re-seeds at the
// sustained pose.
const HEAD_BASELINE_READOPT: int = 30
const HEAD_BASELINE_READOPT_ALPHA: float = 0.3f
// Smile detection from SCRFD's mouth-corner landmarks (available in every
// mode — they arrive with the face box, no extra model). A smile spreads the
// mouth corners laterally, so mouth-corner distance / inter-eye distance
// rises above the user's own resting ratio. Normalizing by inter-eye distance
// keeps the metric invariant to face size and largely to head yaw
// (foreshortening shrinks both distances about equally). Same scheme as EAR:
// a rolling resting baseline with deviation rejection, so a held smile never
// becomes the new "neutral mouth".
const SMILE_BASELINE_WINDOW: int = 5
// Episode thresholds as ratios over the resting baseline: a smile starts
// above SMILE_ON_DEV (+10%) and ends back below SMILE_OFF_DEV (+5%) — the
// hysteresis keeps a trembling grin from re-triggering every frame.
const SMILE_ON_DEV: float = 1.10f
const SMILE_OFF_DEV: float = 1.05f
const SMILE_MIN_MS: long = 250
const SMILE_MAX_MS: long = 8000
const SMILE_REFRACTORY_MS: long = 600
// Continuous remap for mirroring: deviation over resting -> [0,1]. Measured
// real smiles only raise the mouth-corner ratio ~+10-12% over resting, so the
// span is 0.07 (full scale at +10%); the LOW floor absorbs the resting ratio
// noise so a still face maps to 0 (kept small so the mouth starts moving
// early in the smile ramp, not a few hundred ms in).
const SMILE_REMAP_LOW: float = 0.03f
const SMILE_REMAP_SPAN: float = 0.07f
// Head-stability gate: the mouth-corner ratio is only an expression metric
// while the head holds still — pitching the head (a nod) foreshortens the
// lower face and inflates the ratio with no facial action, which reads as a
// smile. Deviation gates match the nod/shake thresholds (a real nod sits at
// or beyond HEAD_NOD_PITCH, so its whole excursion is gated), and the motion
// gate catches the swing even underneath them. The deviation gates must stay
// loose: a natural smile itself lifts the chin by 2-4 degrees (up to ~0.05
// rad), which is a held pose, not motion — that still has to smile.
const SMILE_HEAD_PITCH_GATE: float = HEAD_NOD_PITCH
const SMILE_HEAD_YAW_GATE: float = HEAD_SHAKE_YAW
// Per-frame head motion still allowed while feeding the smile value. Must
// stay below gesture motion (nods/shakes move 0.03-0.1 rad/frame) but above
// the chin lift that naturally accompanies a smile (~0.01-0.02 rad/frame at
// the ~10 fps sample rate) — a tighter gate freezes the mouth mid-smile
// until the head is perfectly still, which reads as a multi-second lag.
const SMILE_HEAD_MOVE_GATE: float = 0.022f
// After any gated frame the head must hold still this many consecutive
// frames before samples count again, so a nod's momentary apex (one quiet
// frame between the down and up swings) cannot slip a sample through.
const SMILE_STABLE_FRAMES: int = 2

class CalibrationSample {
    yaw: float
    pitch: float
    screenX: float
    screenY: float
    constructor(yaw: float, pitch: float, screenX: float, screenY: float) {
        this.yaw = yaw
        this.pitch = pitch
        this.screenX = screenX
        this.screenY = screenY
    }
}

function clamp01(v: float): float {
    if (v < 0.0f) return 0.0f
    if (v > 1.0f) return 1.0f
    return v
}

// Gaze + eye-tracking service. Feeds a face box (from SCRFD) through one of
// three estimators — iris (eye-in-head), neural L2CS (appearance), or geometric
// (head pose) — and produces a stable screen gaze point plus blink/wink state.
// The worker thread owns the estimators; the UI thread reads reactive state.
export class GazeTracker {
    readonly mode: MutableState<GazeMode> = mutableState<GazeMode>(GazeMode.IRIS)
    readonly gazeRadius: MutableState<float> = mutableState<float>(0.0f)
    readonly confidence: MutableState<float> = mutableState<float>(0.0f)
    readonly winkEvent: MutableState<WinkEvent | undefined> = mutableState<WinkEvent | undefined>(undefined)
    readonly headEvent: MutableState<HeadEvent | undefined> = mutableState<HeadEvent | undefined>(undefined)
    readonly calibrating: MutableState<boolean> = mutableState<boolean>(false)
    readonly calibrationDot: MutableState<Point2D | undefined> = mutableState<Point2D | undefined>(undefined)
    // Raw geometric head pose in frame space (available in every mode — it only
    // needs SCRFD's 5 landmarks; level-resting pitch is ~0.55). Published every
    // frame a face is seen; consumers re-baseline and apply selfie mirroring.
    readonly headYaw: MutableState<float> = mutableState<float>(0.0f)
    readonly headPitch: MutableState<float> = mutableState<float>(0.55f)
    // Combined eye openness in [0,1] against the user's own open-EAR baseline
    // (1 = open at baseline, 0 = classified closed). IRIS mode only; holds its
    // last value in the other modes.
    readonly eyeOpenness: MutableState<float> = mutableState<float>(0.7f)
    // Per-eye openness for wink mirroring (same normalization, per eye).
    readonly eyeOpennessLeft: MutableState<float> = mutableState<float>(0.7f)
    readonly eyeOpennessRight: MutableState<float> = mutableState<float>(0.7f)
    // Continuous smile in [0,1] against the user's resting mouth ratio (see
    // the SMILE_* constants). Published every frame a face is seen, all modes.
    readonly mouthSmile: MutableState<float> = mutableState<float>(0.0f)
    readonly smileEvent: MutableState<SmileEvent | undefined> = mutableState<SmileEvent | undefined>(undefined)

    private eyeTracker: EyeTracker = new EyeTracker()
    private irisTracker: IrisTracker = new IrisTracker()
    private gazeDetector: GazeDetector = new GazeDetector()
    private gazeModelLoaded: boolean = false
    private gazeModelFailed: boolean = false
    private irisModelLoaded: boolean = false
    private irisModelFailed: boolean = false
    private modeIndex: AtomicInt = new AtomicInt(GazeMode.IRIS.valueOf())
    private modelDir: string = "../cv/models"
    private smoothedX: float = -1.0f
    private smoothedY: float = -1.0f
    // Raw-point jitter, used to size the "spot of gaze" radius: an EMA of the
    // frame-to-frame movement of the raw estimate, so a flickering point grows a
    // bigger disc and a settled point shrinks it.
    private prevRawX: float = -1.0f
    private prevRawY: float = -1.0f
    private motionEma: float = 0.0f
    private pendingRadius: float = GAZE_RADIUS_MIN
    // Last values published to the UI thread; used to skip redundant
    // publishes when a value has not actually changed, and (with the pending*
    // fields below) to coalesce everything that DID change into one
    // scheduleCallback hop per estimate() call.
    private lastConfidence: float = -1.0f
    private lastRadius: float = -1.0f
    private lastHeadYaw: float = -999.0f
    private lastHeadPitch: float = -999.0f
    private lastEyeOpenness: float = -1.0f
    private lastEyeOpennessLeft: float = -1.0f
    private lastEyeOpennessRight: float = -1.0f
    // Continuous signals changed since the last flush; `undefined` = unchanged
    // this frame. Published together by flushContinuousSignals().
    private pendingHeadYaw: float | undefined = undefined
    private pendingHeadPitch: float | undefined = undefined
    private pendingEyeOpennessLeft: float | undefined = undefined
    private pendingEyeOpennessRight: float | undefined = undefined
    private pendingEyeOpenness: float | undefined = undefined
    private pendingConfidence: float | undefined = undefined
    private pendingGazeRadius: float | undefined = undefined
    private pendingMouthSmile: float | undefined = undefined

    // Blink/wink gesture detection, worker-side. "frame" here means frame-space
    // (which side of the image the eye is on), converted to the user's own
    // left/right only at emit time — see resolveSide().
    // Per-eye rolling open-EAR baselines for adaptive closure detection. A ring
    // buffer per eye (with a running sum) holds the last few clearly-open EAR
    // values; an eye is "closed" once it drops below a fraction of its own mean.
    private baselineLeft: Float32Array = new Float32Array(EAR_BASELINE_WINDOW)
    private baselineRight: Float32Array = new Float32Array(EAR_BASELINE_WINDOW)
    private baselineLeftSum: float = 0.0f
    private baselineRightSum: float = 0.0f
    private baselineCount: int = 0
    private baselineIndex: int = 0
    private gestureActive: boolean = false
    private gestureStartMs: long = 0
    private gestureClosedSamples: int = 0
    private gestureFrameLeftClosed: boolean = false
    private gestureFrameRightClosed: boolean = false
    // Per-eye minimum EAR over the closing episode: a wink's closed-eye dip is
    // far deeper than the slight co-activation dip of the open eye, so the
    // episode is classified by asymmetry, not by flag bits alone.
    private gestureLeftMinEAR: float = 1e9f
    private gestureRightMinEAR: float = 1e9f
    private lastWinkMs: long = 0
    // Per-eye telemetry for wink/openness tuning: per-second minima of EAR and
    // openness plus the current baselines (an instantaneous 1 Hz sample would
    // miss a ~150 ms wink entirely).
    private minEarLeft: float = 1e9f
    private minEarRight: float = 1e9f
    private minOpenLeft: float = 1e9f
    private minOpenRight: float = 1e9f
    private lastEyeDiagMs: long = 0
    // Head-gesture detection, worker-side. A per-axis rolling baseline adapts to
    // the user's resting head pose; a nod is a pitch excursion below it, a shake a
    // yaw excursion that reverses direction.
    private headPitchBaseline: Float32Array = new Float32Array(HEAD_BASELINE_WINDOW)
    private headYawBaseline: Float32Array = new Float32Array(HEAD_BASELINE_WINDOW)
    private headPitchSum: float = 0.0f
    private headYawSum: float = 0.0f
    private headBaselineCount: int = 0
    private headBaselineIndex: int = 0
    // Re-acquisition state (see HEAD_BASELINE_READOPT): fast-EMA of the
    // rejected pose and the consecutive-rejection count.
    private headPendingPitch: float = 0.0f
    private headPendingYaw: float = 0.0f
    private headRejected: int = 0
    private nodActive: boolean = false
    private nodStartMs: long = 0
    private nodUpActive: boolean = false
    private nodUpStartMs: long = 0
    private shakeActive: boolean = false
    private shakeStartMs: long = 0
    private shakeSide: float = 0.0f
    private lastHeadMs: long = 0
    // Shake has its own refractory so a recent nod doesn't block a shake (the
    // two gestures drive different actions: scroll vs. tab).
    private lastShakeMs: long = 0
    // Smile detection, worker-side: rolling resting mouth-ratio baseline plus
    // a hysteresis episode classifier that emits on the return to rest.
    private smileBaseline: Float32Array = new Float32Array(SMILE_BASELINE_WINDOW)
    private smileBaselineSum: float = 0.0f
    private smileBaselineCount: int = 0
    private smileBaselineIndex: int = 0
    private smileActive: boolean = false
    private smileStartMs: long = 0
    private smilePeak: float = 0.0f
    private lastSmileMs: long = 0
    private lastMouthSmile: float = -1.0f
    // Smile stability gate: previous processed-frame head pose (for the
    // motion gate) and the consecutive-stable-frame streak.
    private smilePrevPitch: float = 0.0f
    private smilePrevYaw: float = 0.0f
    private smilePrevValid: boolean = false
    private smileStableFeed: boolean = false
    private smileStableRun: int = 0
    // Diagnostic: throttle for the periodic yaw/pitch log.
    private lastDiagMs: long = 0
    private debug: boolean = false
    // 1 when the incoming frames are mirrored (selfie view). Written from the UI
    // thread, read on the inference worker.
    private mirrored: AtomicInt = new AtomicInt(0)

    private calibrationActive: AtomicInt = new AtomicInt(0)
    private calibrationInitialized: boolean = false
    private targetIndex: int = 0
    private sampleCount: int = 0
    private sampleAccYaw: float = 0.0f
    private sampleAccPitch: float = 0.0f
    private calibrationSamples: CalibrationSample[] = []
    // Fitted mapping: screenX = fit[0] + fit[1]*input, screenY = fit[2] + fit[3]*input.
    private fit: float[] | undefined = undefined

    switchMode(): void {
        if (this.mode.value === GazeMode.GEOMETRIC) {
            this.mode.value = GazeMode.NEURAL
            this.modeIndex.store(GazeMode.NEURAL.valueOf())
        } else if (this.mode.value === GazeMode.NEURAL) {
            this.mode.value = GazeMode.IRIS
            this.modeIndex.store(GazeMode.IRIS.valueOf())
        } else {
            this.mode.value = GazeMode.GEOMETRIC
            this.modeIndex.store(GazeMode.GEOMETRIC.valueOf())
        }
    }

    setMode(mode: GazeMode): void {
        this.mode.value = mode
        this.modeIndex.store(mode.valueOf())
    }

    setModelDir(dir: string): void {
        this.modelDir = dir
    }

    // Diagnostic logging (per-second head-pose dump, gesture events) is off by
    // default: this class runs in a shipped library's inference loop, where
    // continuous console output is production noise.
    setDebug(debug: boolean): void {
        this.debug = debug
    }

    beginCalibration(): void {
        this.fit = undefined
        this.calibrationInitialized = false
        this.calibrationActive.store(1)
        this.calibrating.value = true
        this.calibrationDot.value = this.targetFor(0)
        this.smoothedX = -1.0f
        this.smoothedY = -1.0f
    }

    close(): void {
        this.gazeDetector.close()
        this.irisTracker.close()
        this.gazeModelLoaded = false
        this.gazeModelFailed = false
        this.irisModelLoaded = false
        this.irisModelFailed = false
        this.calibrationActive.store(0)
        this.calibrating.value = false
        this.calibrationDot.value = undefined
    }

    // Clears the last wink event so the consumer can treat it as a one-shot.
    clearWink(): void {
        this.winkEvent.value = undefined
    }

    // Clears the last head-gesture event so the consumer can treat it as a one-shot.
    clearHeadEvent(): void {
        this.headEvent.value = undefined
    }

    // Clears the last smile event so the consumer can treat it as a one-shot.
    clearSmile(): void {
        this.smileEvent.value = undefined
    }

    estimate(pixels: DirectBuffer, width: int, height: int, face: FaceBox): Point2D | undefined {
        let rawX: float = -1.0f
        let rawY: float = -1.0f
        let usedNeural: boolean = false
        let neuralConfidence: float = 0.0f
        // Geometric head pose (always available from 5 landmarks): drives the vertical
        // blend, the geometric fallback, and head-gesture (nod/shake) detection.
        const head = this.eyeTracker.estimate(face)
        const nowMs: long = Date.now()
        // Resting-pose deviation and per-frame motion for the smile stability
        // gate. Frames without a head pose (and the first frame after one)
        // are missing data: detectSmile treats them as transparent instead of
        // gating on invented values.
        let smilePitchDev: float = 0.0f
        let smileYawDev: float = 0.0f
        let smilePitchMove: float = 0.0f
        let smileYawMove: float = 0.0f
        const haveHead = head !== undefined
        if (head !== undefined) {
            const headGesture = this.detectHeadGesture(head.yaw, head.pitch, nowMs)
            if (headGesture !== undefined) {
                scheduleCallback(() => { this.headEvent.value = headGesture })
            }
            if (head.yaw !== this.lastHeadYaw || head.pitch !== this.lastHeadPitch) {
                this.lastHeadYaw = head.yaw
                this.lastHeadPitch = head.pitch
                this.pendingHeadYaw = head.yaw
                this.pendingHeadPitch = head.pitch
            }
            // detectHeadGesture above has already refreshed the resting
            // baselines, so these deviations are against the current window.
            smilePitchDev = Math.abs(head.pitch - this.headBaselineMean(this.headPitchSum))
            smileYawDev = Math.abs(head.yaw - this.headBaselineMean(this.headYawSum))
            if (this.smilePrevValid) {
                smilePitchMove = Math.abs(head.pitch - this.smilePrevPitch)
                smileYawMove = Math.abs(head.yaw - this.smilePrevYaw)
                this.smileStableFeed = true
            } else {
                this.smileStableFeed = false
            }
            this.smilePrevPitch = head.pitch
            this.smilePrevYaw = head.yaw
            this.smilePrevValid = true
        } else {
            this.smilePrevValid = false
            this.smileStableFeed = false
        }
        // Smile needs only the SCRFD mouth-corner landmarks, so it runs in
        // every mode, right beside the (equally landmark-fed) head pose.
        const smile = this.detectSmile(face, nowMs, haveHead, smilePitchDev, smileYawDev, smilePitchMove, smileYawMove)
        if (smile !== undefined) {
            scheduleCallback(() => { this.smileEvent.value = smile })
        }
        if (this.modeIndex.load() === GazeMode.IRIS.valueOf() && this.ensureIrisModel()) {
            const iris = this.irisTracker.estimate(pixels, width, height, face)
            if (iris !== undefined) {
                rawX = this.mapIrisX(iris.offsetX)
                rawY = this.mapIrisY(iris.offsetY)
                // The iris vertical offset alone is ambiguous: eye-down and
                // head-down both push the iris up in the frame, so pure-iris
                // vertical gaze collapses into a narrow band. Blend in the
                // geometric head-pose pitch (nose-vs-mouth line) to recover the
                // coarse up/down direction. The iris still wins the horizontal
                // axis and blink/wink; head pose only corrects the vertical.
                if (head !== undefined) {
                    rawY = rawY * (1.0f - GAZE_VERTICAL_HEAD_WEIGHT) + head.gazeY * GAZE_VERTICAL_HEAD_WEIGHT
                }
                if (this.calibrationActive.load() === 1) {
                    this.collectSample(iris.offsetX, iris.offsetY)
                }
                const wink = this.detectWink(iris.leftEAR, iris.rightEAR, nowMs)
                if (wink !== undefined) {
                    scheduleCallback(() => { this.winkEvent.value = wink })
                }
                const openL = this.eyeOpennessFor(iris.leftEAR, this.baselineLeftSum)
                const openR = this.eyeOpennessFor(iris.rightEAR, this.baselineRightSum)
                if (iris.leftEAR < this.minEarLeft) this.minEarLeft = iris.leftEAR
                if (iris.rightEAR < this.minEarRight) this.minEarRight = iris.rightEAR
                if (openL < this.minOpenLeft) this.minOpenLeft = openL
                if (openR < this.minOpenRight) this.minOpenRight = openR
                if (this.debug && nowMs - this.lastEyeDiagMs >= 1000) {
                    this.lastEyeDiagMs = nowMs
                    console.log("[gaze] eye minEarLeft=" + this.minEarLeft + " minEarRight=" + this.minEarRight +
                        " minOpenLeft=" + this.minOpenLeft + " minOpenRight=" + this.minOpenRight +
                        " baseLeft=" + this.baselineMean(this.baselineLeftSum) +
                        " baseRight=" + this.baselineMean(this.baselineRightSum))
                    this.minEarLeft = 1e9f
                    this.minEarRight = 1e9f
                    this.minOpenLeft = 1e9f
                    this.minOpenRight = 1e9f
                }
                const openness = Math.min(openL, openR).toFloat()
                if (openL !== this.lastEyeOpennessLeft) {
                    this.lastEyeOpennessLeft = openL
                    this.pendingEyeOpennessLeft = openL
                }
                if (openR !== this.lastEyeOpennessRight) {
                    this.lastEyeOpennessRight = openR
                    this.pendingEyeOpennessRight = openR
                }
                if (openness !== this.lastEyeOpenness) {
                    this.lastEyeOpenness = openness
                    this.pendingEyeOpenness = openness
                }
            }
        } else if (this.modeIndex.load() === GazeMode.NEURAL.valueOf() && this.ensureNeuralModel()) {
            const angles = this.gazeDetector.estimate(pixels, width, height, 4, face)
            if (angles !== undefined) {
                usedNeural = true
                neuralConfidence = angles.confidence
                rawX = this.mapScreenX(angles.yaw)
                rawY = this.mapScreenY(angles.pitch)
                if (this.calibrationActive.load() === 1) {
                    this.collectSample(angles.yaw, angles.pitch)
                }
            }
        }
        const confidenceValue = usedNeural ? neuralConfidence : 0.0f
        if (confidenceValue !== this.lastConfidence) {
            this.lastConfidence = confidenceValue
            this.pendingConfidence = confidenceValue
        }
        if (rawX < 0.0f) {
            if (head === undefined) {
                this.flushContinuousSignals()
                return undefined
            }
            rawX = head.gazeX
            rawY = head.gazeY
        }
        const point = this.smooth(rawX, rawY, usedNeural ? neuralConfidence : -1.0f)
        const radius = this.pendingRadius
        if (radius !== this.lastRadius) {
            this.lastRadius = radius
            this.pendingGazeRadius = radius
        }
        this.flushContinuousSignals()
        return point
    }

    // Publishes every continuous signal changed during this estimate() call in
    // a single hop to the UI thread, then clears the pending set. Events
    // (wink/head/smile) stay on their own hops — they are rare by construction.
    private flushContinuousSignals(): void {
        if (this.pendingHeadYaw === undefined && this.pendingHeadPitch === undefined &&
            this.pendingEyeOpennessLeft === undefined && this.pendingEyeOpennessRight === undefined &&
            this.pendingEyeOpenness === undefined && this.pendingConfidence === undefined &&
            this.pendingGazeRadius === undefined && this.pendingMouthSmile === undefined) return
        const yaw = this.pendingHeadYaw
        const pitch = this.pendingHeadPitch
        const opennessLeft = this.pendingEyeOpennessLeft
        const opennessRight = this.pendingEyeOpennessRight
        const openness = this.pendingEyeOpenness
        const confidence = this.pendingConfidence
        const radius = this.pendingGazeRadius
        const smile = this.pendingMouthSmile
        this.pendingHeadYaw = undefined
        this.pendingHeadPitch = undefined
        this.pendingEyeOpennessLeft = undefined
        this.pendingEyeOpennessRight = undefined
        this.pendingEyeOpenness = undefined
        this.pendingConfidence = undefined
        this.pendingGazeRadius = undefined
        this.pendingMouthSmile = undefined
        scheduleCallback(() => {
            if (yaw !== undefined) this.headYaw.value = yaw
            if (pitch !== undefined) this.headPitch.value = pitch
            if (opennessLeft !== undefined) this.eyeOpennessLeft.value = opennessLeft
            if (opennessRight !== undefined) this.eyeOpennessRight.value = opennessRight
            if (openness !== undefined) this.eyeOpenness.value = openness
            if (confidence !== undefined) this.confidence.value = confidence
            if (radius !== undefined) this.gazeRadius.value = radius
            if (smile !== undefined) this.mouthSmile.value = smile
        })
    }

    // Tells the tracker whether incoming frames are mirrored, so reported wink
    // sides stay tied to the user's eyes rather than the image's.
    setMirrored(mirrored: boolean): void {
        this.mirrored.store(mirrored ? 1 : 0)
    }

    // An eye is open if its EAR is above the hard floor and above a fraction of
    // its own rolling open baseline. The baseline comparison is what makes the
    // detector robust to person-to-person and pose-to-pose differences.
    private isOpen(baseline: float, ear: float): boolean {
        if (ear <= EAR_FLOOR) return false
        return ear > baseline * EAR_CLOSE_RATIO
    }

    // Continuous openness in [0,1] for avatar mirroring: an eye's EAR
    // normalized against its own rolling open baseline, remapped through the
    // OPENNESS_REMAP_* window. The floor at EAR_FLOOR keeps the ratio finite
    // before the baseline warms up.
    private eyeOpennessFor(ear: float, baselineSum: float): float {
        const base = Math.max(this.baselineMean(baselineSum), EAR_FLOOR).toFloat()
        return clamp01((ear / base - OPENNESS_REMAP_LOW) / OPENNESS_REMAP_SPAN)
    }

    // Feeds one frame's clearly-open EAR values into both baselines, replacing
    // the oldest entries in the ring buffers. Samples that might be a closing or
    // closed eye are skipped so a wink never drags its own baseline down.
    private updateBaseline(leftEAR: float, rightEAR: float): void {
        const leftOpen = leftEAR >= EAR_MIN_OPEN
        const rightOpen = rightEAR >= EAR_MIN_OPEN
        if (!leftOpen || !rightOpen) return
        const idx = this.baselineIndex
        if (this.baselineCount >= EAR_BASELINE_WINDOW) {
            this.baselineLeftSum = (this.baselineLeftSum - this.baselineLeft[idx]).toFloat()
            this.baselineRightSum = (this.baselineRightSum - this.baselineRight[idx]).toFloat()
        } else {
            this.baselineCount++
        }
        this.baselineLeft[idx] = leftEAR
        this.baselineRight[idx] = rightEAR
        this.baselineLeftSum += leftEAR
        this.baselineRightSum += rightEAR
        this.baselineIndex = (idx + 1) % EAR_BASELINE_WINDOW
    }

    // Mean of the current baseline window, 0 before it has warmed up.
    private baselineMean(sum: float): float {
        return this.baselineCount === 0 ? 0.0f : sum / this.baselineCount.toFloat()
    }

    // Feeds a resting head-pose sample into the per-axis baselines. Samples that
    // deviate from the current baseline are skipped so a nod/shake never drags its
    // own baseline toward the gesture — but rejection without re-acquisition
    // deadlocks (a baseline left behind by a gesture blocks nod/shake and the
    // smile gate forever), so a sustained deviation re-seeds the window at the
    // pose the head actually settled into.
    private updateHeadBaseline(yaw: float, pitch: float): void {
        const pitchBase = this.headBaselineMean(this.headPitchSum)
        const yawBase = this.headBaselineMean(this.headYawSum)
        const pitchDelta = pitch - pitchBase
        const yawDelta = yaw - yawBase
        if (this.headBaselineCount > 0 &&
            (pitchDelta >= HEAD_NOD_PITCH || pitchDelta <= -HEAD_NOD_PITCH ||
             yawDelta >= HEAD_SHAKE_YAW || yawDelta <= -HEAD_SHAKE_YAW)) {
            this.headPendingPitch += (pitch - this.headPendingPitch) * HEAD_BASELINE_READOPT_ALPHA
            this.headPendingYaw += (yaw - this.headPendingYaw) * HEAD_BASELINE_READOPT_ALPHA
            this.headRejected++
            if (this.headRejected >= HEAD_BASELINE_READOPT) {
                for (let i: int = 0; i < HEAD_BASELINE_WINDOW; i++) {
                    this.headPitchBaseline[i] = this.headPendingPitch
                    this.headYawBaseline[i] = this.headPendingYaw
                }
                this.headBaselineCount = HEAD_BASELINE_WINDOW
                this.headPitchSum = this.headPendingPitch * HEAD_BASELINE_WINDOW.toFloat()
                this.headYawSum = this.headPendingYaw * HEAD_BASELINE_WINDOW.toFloat()
                this.headRejected = 0
                this.headPendingPitch = 0.0f
                this.headPendingYaw = 0.0f
            }
            return
        }
        this.headRejected = 0
        const idx = this.headBaselineIndex
        if (this.headBaselineCount >= HEAD_BASELINE_WINDOW) {
            this.headPitchSum = (this.headPitchSum - this.headPitchBaseline[idx]).toFloat()
            this.headYawSum = (this.headYawSum - this.headYawBaseline[idx]).toFloat()
        } else {
            this.headBaselineCount++
        }
        this.headPitchBaseline[idx] = pitch
        this.headYawBaseline[idx] = yaw
        this.headPitchSum += pitch
        this.headYawSum += yaw
        this.headBaselineIndex = (idx + 1) % HEAD_BASELINE_WINDOW
    }

    private headBaselineMean(sum: float): float {
        return this.headBaselineCount === 0 ? 0.0f : sum / this.headBaselineCount.toFloat()
    }

    // Detects a nod (pitch excursion below baseline then return) or a shake (yaw
    // excursion that reverses direction), classified on the return to rest.
    private detectHeadGesture(yaw: float, pitch: float, nowMs: long): HeadEvent | undefined {
        this.updateHeadBaseline(yaw, pitch)
        const pitchBase = this.headBaselineMean(this.headPitchSum)
        const yawBase = this.headBaselineMean(this.headYawSum)
        const nodDown = pitchBase - pitch
        const nodUp = pitch - pitchBase
        const yawDeviation = yaw - yawBase

        if (this.debug && nowMs - this.lastDiagMs >= 1000) {
            this.lastDiagMs = nowMs
            console.log("[gaze] yawDev=" + yawDeviation + " nodDown=" + nodDown + " nodUp=" + nodUp)
        }

        if (!this.nodActive) {
            if (nodDown > HEAD_NOD_PITCH && nowMs - this.lastHeadMs >= HEAD_REFRACTORY_MS) {
                this.nodActive = true
                this.nodStartMs = nowMs
            }
        } else {
            const duration = nowMs - this.nodStartMs
            if (nodDown < HEAD_NOD_PITCH * 0.4f) {
                this.nodActive = false
                if (duration >= HEAD_MIN_MS && duration <= HEAD_MAX_MS) {
                    this.lastHeadMs = nowMs
                    if (this.debug) console.log("[gaze] NOD down durMs=" + duration)
                    return new HeadEvent(HeadGesture.NOD)
                }
            } else if (duration > HEAD_MAX_MS) {
                this.nodActive = false
            }
        }

        // Chin-up tilt is the mirror of a nod: pitch rises above baseline. A nod
        // down and a nod up can never be active at once (opposite signs of the
        // same excursion), so the two share the axis without stepping on each other.
        if (!this.nodUpActive) {
            if (nodUp > HEAD_NOD_PITCH && nowMs - this.lastHeadMs >= HEAD_REFRACTORY_MS) {
                this.nodUpActive = true
                this.nodUpStartMs = nowMs
            }
        } else {
            const duration = nowMs - this.nodUpStartMs
            if (nodUp < HEAD_NOD_PITCH * 0.4f) {
                this.nodUpActive = false
                if (duration >= HEAD_MIN_MS && duration <= HEAD_MAX_MS) {
                    this.lastHeadMs = nowMs
                    if (this.debug) console.log("[gaze] NOD up durMs=" + duration)
                    return new HeadEvent(HeadGesture.NOD_UP)
                }
            } else if (duration > HEAD_MAX_MS) {
                this.nodUpActive = false
            }
        }

        if (!this.shakeActive) {
            if ((yawDeviation > HEAD_SHAKE_YAW || yawDeviation < -HEAD_SHAKE_YAW) &&
                nowMs - this.lastShakeMs >= HEAD_REFRACTORY_MS) {
                this.shakeActive = true
                this.shakeStartMs = nowMs
                this.shakeSide = yawDeviation > 0.0f ? 1.0f : -1.0f
            }
        } else {
            const duration = nowMs - this.shakeStartMs
            const currentSide = yawDeviation > 0.0f ? 1.0f : -1.0f
            const returned = yawDeviation < HEAD_SHAKE_YAW * 0.4f && yawDeviation > -HEAD_SHAKE_YAW * 0.4f
            if (currentSide !== this.shakeSide) {
                this.shakeActive = false
                if (duration >= HEAD_MIN_MS && duration <= HEAD_MAX_MS) {
                    this.lastShakeMs = nowMs
                    // Report the initial direction: which way the head moved first.
                    if (this.debug) console.log("[gaze] SHAKE detected side=" + this.shakeSide + " durMs=" + duration)
                    return new HeadEvent(this.shakeSide > 0.0f ? HeadGesture.SHAKE_RIGHT : HeadGesture.SHAKE_LEFT)
                }
            } else if (returned || duration > HEAD_MAX_MS) {
                this.shakeActive = false
            }
        }

        return undefined
    }

    // Mouth-corner spread normalized by inter-eye distance; < 0 when the
    // landmarks are missing or degenerate.
    private mouthRatio(face: FaceBox): float {
        const landmarks = face.landmarks
        if (landmarks.length < 5) return -1.0f
        const mouthDeltaX = landmarks[3].x - landmarks[4].x
        const mouthDeltaY = landmarks[3].y - landmarks[4].y
        const eyeDeltaX = landmarks[0].x - landmarks[1].x
        const eyeDeltaY = landmarks[0].y - landmarks[1].y
        const eyeDist = Math.sqrt((eyeDeltaX * eyeDeltaX + eyeDeltaY * eyeDeltaY).toDouble()).toFloat()
        if (eyeDist < 1e-4f) return -1.0f
        return Math.sqrt((mouthDeltaX * mouthDeltaX + mouthDeltaY * mouthDeltaY).toDouble()).toFloat() / eyeDist
    }

    // Tracks mouth-corner spread against the user's resting baseline:
    // publishes the continuous smile value every frame and emits a SmileEvent
    // once a completed episode relaxes (the same classification-on-return
    // shape as nod/shake — the event carries the episode's peak intensity).
    // Samples taken while the head is moving or past the nod/shake deviation
    // are ignored entirely (see SMILE_HEAD_*_GATE): a nod's foreshortening is
    // geometry, not expression. A held chin-lift (smiling often lifts the
    // head) is a pose, not motion, so only the deviation gates bound it.
    private detectSmile(face: FaceBox, nowMs: long, haveHead: boolean, pitchDev: float, yawDev: float, pitchMove: float, yawMove: float): SmileEvent | undefined {
        const ratio = this.mouthRatio(face)
        if (ratio <= 0.0f) return undefined
        // Missing head pose (or the first frame after a gap) is transparent:
        // hold the output and leave the episode machine and streak untouched.
        if (!haveHead || !this.smileStableFeed) return undefined
        // Stability gate: freeze the published value, cancel any running
        // episode, and keep the distorted sample out of the resting baseline.
        // Holding the last output (rather than forcing 0) means a real smile
        // that survives into a head movement keeps its level instead of
        // snapping shut. Reopening needs SMILE_STABLE_FRAMES consecutive
        // still frames, so a nod's apex cannot slip a sample through.
        if (pitchDev > SMILE_HEAD_PITCH_GATE || yawDev > SMILE_HEAD_YAW_GATE ||
            pitchMove > SMILE_HEAD_MOVE_GATE || yawMove > SMILE_HEAD_MOVE_GATE) {
            this.smileStableRun = 0
            this.smileActive = false
            return undefined
        }
        this.smileStableRun++
        if (this.smileStableRun < SMILE_STABLE_FRAMES) return undefined
        const base = this.smileBaselineMean()
        let dev: float = 1.0f
        if (base > 0.0f) {
            dev = ratio / base
            // Deviation rejection: only clearly-resting samples refresh the
            // baseline, so a held smile cannot become the new neutral mouth.
            if (dev < SMILE_ON_DEV) this.pushSmileBaseline(ratio)
        } else {
            this.pushSmileBaseline(ratio)
        }
        const smile = clamp01((dev - 1.0f - SMILE_REMAP_LOW) / SMILE_REMAP_SPAN)
        if (smile !== this.lastMouthSmile) {
            this.lastMouthSmile = smile
            this.pendingMouthSmile = smile
        }

        if (!this.smileActive) {
            if (dev > SMILE_ON_DEV && nowMs - this.lastSmileMs >= SMILE_REFRACTORY_MS) {
                this.smileActive = true
                this.smileStartMs = nowMs
                this.smilePeak = smile
            }
            return undefined
        }
        if (smile > this.smilePeak) this.smilePeak = smile
        if (dev < SMILE_OFF_DEV) {
            this.smileActive = false
            const duration = nowMs - this.smileStartMs
            if (duration >= SMILE_MIN_MS && duration <= SMILE_MAX_MS) {
                this.lastSmileMs = nowMs
                if (this.debug) console.log("[gaze] SMILE durMs=" + duration + " peak=" + this.smilePeak)
                return new SmileEvent(this.smilePeak)
            }
        } else if (nowMs - this.smileStartMs > SMILE_MAX_MS) {
            this.smileActive = false
        }
        return undefined
    }

    private pushSmileBaseline(ratio: float): void {
        const idx = this.smileBaselineIndex
        if (this.smileBaselineCount >= SMILE_BASELINE_WINDOW) {
            this.smileBaselineSum = (this.smileBaselineSum - this.smileBaseline[idx]).toFloat()
        } else {
            this.smileBaselineCount++
        }
        this.smileBaseline[idx] = ratio
        this.smileBaselineSum += ratio
        this.smileBaselineIndex = (idx + 1) % SMILE_BASELINE_WINDOW
    }

    private smileBaselineMean(): float {
        return this.smileBaselineCount === 0 ? 0.0f : this.smileBaselineSum / this.smileBaselineCount.toFloat()
    }

    // Maps the frame-space eye that closed onto the user's own left/right.
    // The iris tracker reads landmarks[0] as `leftEAR`, which is the eye on the
    // left of the *image*. Un-mirrored, the user faces the camera, so image-left
    // is the user's right eye; a mirrored selfie view flips that back.
    private resolveSide(frameLeftClosed: boolean): WinkSide {
        const userLeft = this.mirrored.load() === 1 ? frameLeftClosed : !frameLeftClosed
        return userLeft ? WinkSide.LEFT : WinkSide.RIGHT
    }

    // Accumulates a closed-eyes episode and classifies it once both eyes reopen.
    //
    // Classifying on the closing edge (the previous approach) cannot tell a wink
    // from a blink: eyelids rarely cross the threshold on the same sample, so a
    // blink looks like one eye closing alone and fires a spurious wink. Waiting
    // for the reopen lets us look at the whole episode — if both eyes were shut
    // at any point during it, it was a blink.
    private detectWink(leftEAR: float, rightEAR: float, nowMs: long): WinkEvent | undefined {
        const leftBase = this.baselineMean(this.baselineLeftSum)
        const rightBase = this.baselineMean(this.baselineRightSum)
        const leftOpen = this.isOpen(leftBase, leftEAR)
        const rightOpen = this.isOpen(rightBase, rightEAR)
        this.updateBaseline(leftEAR, rightEAR)

        if (!leftOpen || !rightOpen) {
            if (!this.gestureActive) {
                if (nowMs - this.lastWinkMs < WINK_REFRACTORY_MS) return undefined
                this.gestureActive = true
                this.gestureStartMs = nowMs
                this.gestureClosedSamples = 0
                this.gestureFrameLeftClosed = false
                this.gestureFrameRightClosed = false
                this.gestureLeftMinEAR = 1e9f
                this.gestureRightMinEAR = 1e9f
            }
            this.gestureClosedSamples++
            if (!leftOpen) this.gestureFrameLeftClosed = true
            if (!rightOpen) this.gestureFrameRightClosed = true
            if (leftEAR < this.gestureLeftMinEAR) this.gestureLeftMinEAR = leftEAR
            if (rightEAR < this.gestureRightMinEAR) this.gestureRightMinEAR = rightEAR
            return undefined
        }

        if (!this.gestureActive) return undefined
        this.gestureActive = false

        const duration = nowMs - this.gestureStartMs
        if (this.gestureClosedSamples < WINK_MIN_CLOSED_SAMPLES) return undefined
        if (duration < WINK_MIN_MS || duration > WINK_MAX_MS) return undefined

        this.lastWinkMs = nowMs
        if (this.gestureFrameLeftClosed && this.gestureFrameRightClosed) {
            // Both eyes tripped the closed flag — but winking often drags the
            // open eye's EAR into the closed band through facial
            // co-activation. Only a genuine blink closes both eyes about
            // equally; when one eye's minimum is far below the other's, it
            // was a wink of the more-closed eye.
            const leftMuchMoreClosed = this.gestureLeftMinEAR < this.gestureRightMinEAR * 0.55f
            const rightMuchMoreClosed = this.gestureRightMinEAR < this.gestureLeftMinEAR * 0.55f
            if (!leftMuchMoreClosed && !rightMuchMoreClosed) {
                if (this.debug) console.log("[gaze] WINK blink durMs=" + duration +
                    " minL=" + this.gestureLeftMinEAR + " minR=" + this.gestureRightMinEAR)
                return new WinkEvent(WinkSide.BLINK)
            }
            const blinkSide = this.resolveSide(leftMuchMoreClosed)
            if (this.debug) console.log("[gaze] WINK side=" + blinkSide + " durMs=" + duration +
                " minL=" + this.gestureLeftMinEAR + " minR=" + this.gestureRightMinEAR)
            return new WinkEvent(blinkSide)
        }
        const winkSide = this.resolveSide(this.gestureFrameLeftClosed)
        if (this.debug) console.log("[gaze] WINK side=" + winkSide + " durMs=" + duration +
            " minL=" + this.gestureLeftMinEAR + " minR=" + this.gestureRightMinEAR)
        return new WinkEvent(winkSide)
    }

    private mapScreenX(yaw: float): float {
        if (this.fit !== undefined) {
            return clamp01(this.fit![0] + this.fit![1] * yaw)
        }
        // Gaze360 convention: positive yaw = left.
        return clamp01(0.5f - yaw / (2.0f * GAZE_YAW_HALF_FOV))
    }

    private mapScreenY(pitch: float): float {
        if (this.fit !== undefined) {
            return clamp01(this.fit![2] + this.fit![3] * pitch)
        }
        // Gaze360 convention: positive pitch = down.
        return clamp01(0.5f + pitch / (2.0f * GAZE_PITCH_HALF_FOV))
    }

    private mapIrisX(offsetX: float): float {
        if (this.fit !== undefined) {
            return clamp01(this.fit![0] + this.fit![1] * offsetX)
        }
        return clamp01(0.5f + offsetX * IRIS_GAIN)
    }

    private mapIrisY(offsetY: float): float {
        if (this.fit !== undefined) {
            return clamp01(this.fit![2] + this.fit![3] * offsetY)
        }
        // Negated: the iris-landmark vertical offset is signed such that a positive
        // offset means the iris drifted *up*, but screen y grows downward. Without
        // the flip, looking down moved the gaze point up the screen.
        return clamp01(0.5f - offsetY * IRIS_GAIN)
    }

    private ensureNeuralModel(): boolean {
        if (this.gazeModelLoaded) return true
        if (this.gazeModelFailed) return false
        if (this.gazeDetector.load(this.modelDir + "/" + GAZE_PARAM, this.modelDir + "/" + GAZE_BIN)) {
            this.gazeModelLoaded = true
            return true
        }
        this.gazeModelFailed = true
        console.error("[GAZE] neural model load failed")
        return false
    }

    private ensureIrisModel(): boolean {
        if (this.irisModelLoaded) return true
        if (this.irisModelFailed) return false
        if (this.irisTracker.load(this.modelDir + "/" + IRIS_PARAM, this.modelDir + "/" + IRIS_BIN)) {
            this.irisModelLoaded = true
            return true
        }
        this.irisModelFailed = true
        console.error("[IRIS] iris model load failed")
        return false
    }

    private collectSample(yaw: float, pitch: float): void {
        if (!this.calibrationInitialized) {
            this.calibrationInitialized = true
            this.targetIndex = 0
            this.sampleCount = 0
            this.sampleAccYaw = 0.0f
            this.sampleAccPitch = 0.0f
            this.calibrationSamples = []
        }
        this.sampleAccYaw += yaw
        this.sampleAccPitch += pitch
        this.sampleCount++
        if (this.sampleCount < CALIBRATION_SAMPLES_PER_TARGET) return

        const target = this.targetFor(this.targetIndex)
        this.calibrationSamples.push(new CalibrationSample(
            this.sampleAccYaw / this.sampleCount.toFloat(),
            this.sampleAccPitch / this.sampleCount.toFloat(),
            target.x, target.y))
        this.targetIndex++
        this.sampleCount = 0
        this.sampleAccYaw = 0.0f
        this.sampleAccPitch = 0.0f

        if (this.targetIndex >= CALIBRATION_TARGET_COUNT) {
            this.fitCalibration()
            this.calibrationActive.store(0)
            this.calibrationInitialized = false
            scheduleCallback(() => {
                this.calibrating.value = false
                this.calibrationDot.value = undefined
            })
        } else {
            const next = this.targetFor(this.targetIndex)
            scheduleCallback(() => { this.calibrationDot.value = next })
        }
    }

    private targetFor(index: int): Point2D {
        if (index === 0) return new Point2D(0.5f, 0.5f)
        if (index === 1) return new Point2D(0.15f, 0.15f)
        if (index === 2) return new Point2D(0.85f, 0.15f)
        if (index === 3) return new Point2D(0.15f, 0.85f)
        return new Point2D(0.85f, 0.85f)
    }

    private fitCalibration(): void {
        const sampleTotal: int = this.calibrationSamples.length
        if (sampleTotal < 3) return

        let meanYaw: double = 0.0
        let meanPitch: double = 0.0
        let meanX: double = 0.0
        let meanY: double = 0.0
        for (let i: int = 0; i < sampleTotal; i++) {
            meanYaw += this.calibrationSamples[i].yaw.toDouble()
            meanPitch += this.calibrationSamples[i].pitch.toDouble()
            meanX += this.calibrationSamples[i].screenX.toDouble()
            meanY += this.calibrationSamples[i].screenY.toDouble()
        }
        meanYaw /= sampleTotal.toDouble()
        meanPitch /= sampleTotal.toDouble()
        meanX /= sampleTotal.toDouble()
        meanY /= sampleTotal.toDouble()

        let varYaw: double = 0.0
        let covYawX: double = 0.0
        let varPitch: double = 0.0
        let covPitchY: double = 0.0
        for (let i: int = 0; i < sampleTotal; i++) {
            const dyaw = this.calibrationSamples[i].yaw.toDouble() - meanYaw
            const dpitch = this.calibrationSamples[i].pitch.toDouble() - meanPitch
            varYaw += dyaw * dyaw
            covYawX += dyaw * (this.calibrationSamples[i].screenX.toDouble() - meanX)
            varPitch += dpitch * dpitch
            covPitchY += dpitch * (this.calibrationSamples[i].screenY.toDouble() - meanY)
        }
        if (varYaw < 1e-6 || varPitch < 1e-6) return

        const a1 = covYawX / varYaw
        const a0 = meanX - a1 * meanYaw
        const b1 = covPitchY / varPitch
        const b0 = meanY - b1 * meanPitch
        this.fit = [a0.toFloat(), a1.toFloat(), b0.toFloat(), b1.toFloat()]
    }

    private smooth(x: float, y: float, confidence: float): Point2D {
        if (this.smoothedX < 0.0f) {
            this.smoothedX = x
            this.smoothedY = y
            this.prevRawX = x
            this.prevRawY = y
            return new Point2D(x, y)
        }
        // Confidence < 0 means the geometric estimator (no softmax confidence);
        // use a fixed blend then. Otherwise scale the blend by confidence so an
        // unsure neural prediction holds position instead of jumping.
        let alpha = GAZE_SMOOTHING
        if (confidence >= 0.0f) {
            alpha = 0.03f + 0.4f * clamp01(confidence * 2.0f)
        }
        // Track raw-point jitter: an EMA of the distance the raw estimate moves
        // between frames, so the spot grows while the gaze darts around.
        const dx = x - this.prevRawX
        const dy = y - this.prevRawY
        const move = Math.sqrt((dx * dx + dy * dy).toDouble()).toFloat()
        this.prevRawX = x
        this.prevRawY = y
        this.motionEma = this.motionEma + (move - this.motionEma) * GAZE_RADIUS_MOTION_ALPHA

        let radius = GAZE_RADIUS_MIN + this.motionEma * GAZE_RADIUS_MOTION_GAIN
        if (confidence >= 0.0f) {
            radius += (1.0f - clamp01(confidence)) * GAZE_RADIUS_CONFIDENCE_GAIN
        }
        if (radius > GAZE_RADIUS_MAX) radius = GAZE_RADIUS_MAX
        this.pendingRadius = radius

        this.smoothedX = this.smoothedX + (x - this.smoothedX) * alpha
        this.smoothedY = this.smoothedY + (y - this.smoothedY) * alpha
        return new Point2D(this.smoothedX, this.smoothedY)
    }
}
