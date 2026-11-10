/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

import { ShaderController } from "../shader-controller"
import { AvatarBehaviorState, BehaviorStateConfig, GazeTarget } from "./states"
import { AvatarExpression, ExpressionTargets } from "./expressions"
import { AvatarGesture, QueuedGesture } from "./gestures"

class SpringValue {
    private current: number
    private target: number
    private velocity: number
    private stiffness: number
    private damping: number

    constructor(initial: number, stiffness: number = 8.0, damping: number = 4.0) {
        this.current = initial
        this.target = initial
        this.velocity = 0.0
        this.stiffness = stiffness
        this.damping = damping
    }

    setTarget(value: number): void {
        this.target = value
    }

    // Retune the response profile (mirror mode stiffens the mouth springs so
    // expressions track with ~100 ms latency instead of the default ~1 s).
    setResponse(stiffness: number, damping: number): void {
        this.stiffness = stiffness
        this.damping = damping
    }

    get value(): number {
        return this.current
    }

    update(dt: number): void {
        const force = (this.target - this.current) * this.stiffness
        const dampingForce = -this.velocity * this.damping
        this.velocity += (force + dampingForce) * dt
        this.current += this.velocity * dt
    }
}

export class AvatarShaderDriver {
    private controller: ShaderController

    // Expression springs
    private mouthOpen: SpringValue
    private mouthWidth: SpringValue
    private browHeight: SpringValue
    private browFurrow: SpringValue
    private eyeOpenness: SpringValue

    // Gaze springs
    private gazeX: SpringValue
    private gazeY: SpringValue

    // Mood springs
    private energy: SpringValue
    private valence: SpringValue

    // Gesture
    private activeGesture: QueuedGesture | undefined
    private gestureHandsUp: SpringValue
    private gestureAction: SpringValue
    private gestureSomersault: SpringValue

    // Mirror head motion (only pushed to the shader when enabled)
    private headYaw: SpringValue
    private headPitch: SpringValue
    private headOffsetX: SpringValue
    private headOffsetY: SpringValue
    // Per-eye openness for wink mirroring; follow the combined spring unless
    // the mirror drives them individually via setEyesOpenness().
    private eyeOpennessL: SpringValue
    private eyeOpennessR: SpringValue
    private headMotionEnabled: boolean = false

    // Speech
    private audioEnergy: number = 0.0

    // Tears
    private tearAmount: SpringValue

    // State
    private currentState: AvatarBehaviorState = AvatarBehaviorState.IDLE
    private currentExpression: AvatarExpression = AvatarExpression.NEUTRAL
    private lastTimestampMs: number = 0

    constructor(controller: ShaderController) {
        this.controller = controller
        this.mouthOpen = new SpringValue(0.0, 12.0, 5.5)
        this.mouthWidth = new SpringValue(0.0, 10.0, 5.0)
        this.browHeight = new SpringValue(0.5, 8.0, 4.5)
        this.browFurrow = new SpringValue(0.0, 9.0, 4.5)
        this.eyeOpenness = new SpringValue(0.7, 10.0, 5.0)
        this.tearAmount = new SpringValue(0.0, 5.0, 3.5)
        this.gazeX = new SpringValue(0.0, 6.0, 4.0)
        this.gazeY = new SpringValue(0.0, 6.0, 4.0)
        this.energy = new SpringValue(0.3, 5.0, 3.5)
        this.valence = new SpringValue(0.5, 5.0, 3.5)
        this.gestureHandsUp = new SpringValue(0.0, 10.0, 4.5)
        this.gestureAction = new SpringValue(0.0, 10.0, 4.5)
        this.gestureSomersault = new SpringValue(0.0, 10.0, 4.5)
        this.headYaw = new SpringValue(0.0, 6.0, 4.0)
        this.headPitch = new SpringValue(0.0, 6.0, 4.0)
        this.headOffsetX = new SpringValue(0.0, 6.0, 4.0)
        this.headOffsetY = new SpringValue(0.0, 6.0, 4.0)
        this.eyeOpennessL = new SpringValue(0.7, 10.0, 5.0)
        this.eyeOpennessR = new SpringValue(0.7, 10.0, 5.0)
    }

    setExpression(expr: AvatarExpression, intensity: number = 1.0): void {
        this.currentExpression = expr
        const targets = ExpressionTargets.forExpressionWithIntensity(expr, intensity)
        this.mouthOpen.setTarget(targets.mouthOpen)
        this.mouthWidth.setTarget(targets.mouthWidth)
        this.browHeight.setTarget(targets.browHeight)
        this.browFurrow.setTarget(targets.browFurrow)
        this.eyeOpenness.setTarget(targets.eyeOpenness)
        this.tearAmount.setTarget(targets.tearAmount)
    }

    setBehaviorState(state: AvatarBehaviorState): void {
        this.currentState = state
        const config = BehaviorStateConfig.forState(state)
        this.energy.setTarget(config.energy)
        this.valence.setTarget(config.valence)
        this.setExpression(config.defaultExpression)
        this.applyGazeTarget(config.gaze)
    }

    startGesture(gesture: AvatarGesture, currentTimeMs: number): void {
        this.activeGesture = new QueuedGesture(gesture, currentTimeMs)
        this.gestureHandsUp.setTarget(gesture.handsUp)
        this.gestureAction.setTarget(gesture.action)
        this.gestureSomersault.setTarget(gesture.somersault)
    }

    setAudioEnergy(energy: number): void {
        this.audioEnergy = energy
    }

    setGazeTarget(gaze: GazeTarget): void {
        this.applyGazeTarget(gaze)
    }

    setGazeDirection(x: number, y: number): void {
        this.gazeX.setTarget(x)
        this.gazeY.setTarget(y)
    }

    setHeadMotionEnabled(enabled: boolean): void {
        this.headMotionEnabled = enabled
        if (enabled) {
            // Mirror mode: the default mouth springs (stiffness ~10-12) settle
            // in ~1 s, which reads as a ~1 s lag between the user's smile and
            // the avatar's. Retune to a critically damped ~130 ms response so
            // mirrored expressions land near-live.
            this.mouthOpen.setResponse(60.0, 16.0)
            this.mouthWidth.setResponse(60.0, 16.0)
            // Per-eye openness springs too: the default (10, 5) response needs
            // ~1 s to climb back open, so a released wink (or blink) reads as
            // stuck shut long after the eye reopened.
            this.eyeOpennessL.setResponse(60.0, 16.0)
            this.eyeOpennessR.setResponse(60.0, 16.0)
        }
    }

    // Discrete-gesture accent (nod/shake): replaces any running accent; the
    // overlay decays by itself in update(), so no clear call is needed.
    setGestureAccent(yaw: number, pitch: number): void {
        if (!isFinite(yaw) || !isFinite(pitch)) return
        this.accentYaw = Math.max(-0.4, Math.min(0.4, yaw))
        this.accentPitch = Math.max(-0.4, Math.min(0.4, pitch))
    }

    // Head-motion mirror input: yaw/pitch in radians, offsets in shader units.
    // Clamped here as the boundary check (the shader clamps yaw/pitch again);
    // non-finite values are dropped so one bad frame can't latch NaN into the
    // springs, which never recover on their own.
    setHeadMotion(yaw: number, pitch: number, offsetX: number, offsetY: number): void {
        if (!isFinite(yaw) || !isFinite(pitch) || !isFinite(offsetX) || !isFinite(offsetY)) return
        this.headYaw.setTarget(Math.max(-0.4, Math.min(0.4, yaw)))
        this.headPitch.setTarget(Math.max(-0.4, Math.min(0.4, pitch)))
        this.headOffsetX.setTarget(Math.max(-0.15, Math.min(0.15, offsetX)))
        this.headOffsetY.setTarget(Math.max(-0.15, Math.min(0.15, offsetY)))
    }

    // Continuous blink mirroring, independent of the expression presets.
    // Sets the combined spring and both per-eye springs (a wink later
    // overrides one side via setEyesOpenness).
    setEyeOpenness(openness: number): void {
        if (!isFinite(openness)) return
        const clamped = Math.max(0.0, Math.min(1.0, openness))
        // Symmetric drive cancels any running wink hold (e.g. the mirror's
        // no-face neutral reset must not keep one eye shut).
        this.winkSide = 0.0
        this.winkHoldMs = 0.0
        this.eyeOpenness.setTarget(clamped)
        this.eyeOpennessL.setTarget(clamped)
        this.eyeOpennessR.setTarget(clamped)
    }

    // Per-eye blink/wink mirroring: each eye tracks its own openness.
    setEyesOpenness(left: number, right: number): void {
        if (!isFinite(left) || !isFinite(right)) return
        this.eyeOpennessL.setTarget(Math.max(0.0, Math.min(1.0, left)))
        this.eyeOpennessR.setTarget(Math.max(0.0, Math.min(1.0, right)))
    }

    // Wink accent (mirror): a wink lasts ~200–300 ms but only 2–3 CV samples
    // reach the driver at camera cadence — not enough for the openness spring
    // to read as a deliberate wink. The mirror calls this whenever the per-eye
    // states show a wink; the driver then holds that eye shut for a fixed tail
    // past the last call, counted down in the fixed-step loop (no timers).
    setWinkAccent(side: number): void {
        if (side !== -1.0 && side !== 1.0) return
        this.winkSide = side
        this.winkHoldMs = AvatarShaderDriver.WINK_HOLD_MS
    }

    // Continuous mouth mirroring (smile): width in [-1,1] (positive curves the
    // mouth up — the HAPPY preset peaks at 0.8), jaw open in [0,1]. Like
    // setEyesOpenness it runs alongside the expression presets: presets set
    // targets once on state entry, the mirror keeps pushing per frame.
    setMouth(width: number, open: number): void {
        if (!isFinite(width) || !isFinite(open)) return
        this.mouthWidth.setTarget(Math.max(-1.0, Math.min(1.0, width)))
        this.mouthOpen.setTarget(Math.max(0.0, Math.min(1.0, open)))
    }

    get behaviorState(): AvatarBehaviorState {
        return this.currentState
    }

    get expression(): AvatarExpression {
        return this.currentExpression
    }

    getGestureProgress(currentTimeMs: number): number {
        const g = this.activeGesture
        if (g === undefined) return 1.0
        return g.progress(currentTimeMs)
    }

    isGestureActive(currentTimeMs: number): boolean {
        const g = this.activeGesture
        if (g === undefined) return false
        if (g.isFinished(currentTimeMs)) {
            this.endGesture()
            return false
        }
        return true
    }

    private static readonly FIXED_DT: number = 1.0 / 60.0
    // Gesture accent: an impulse added on top of the mirrored head pose,
    // decaying exponentially at the fixed-step rate (~0.35 s time constant).
    // It is not spring-filtered: it lands the same step the gesture fires,
    // which is what makes a nod/shake read as a deliberate snap next to the
    // slower posture springs driven at camera cadence.
    private static readonly ACCENT_DECAY: number = 0.95
    private static readonly ACCENT_EPSILON: number = 0.005
    private accentYaw: number = 0.0
    private accentPitch: number = 0.0
    // Wink accent: hold the winking eye shut this long past the last wink
    // sample — long enough to read as deliberate, short enough that the
    // reopen still looks prompt.
    private static readonly WINK_HOLD_MS: number = 250.0
    private winkSide: number = 0.0 // -1 = left, +1 = right, 0 = none
    private winkHoldMs: number = 0.0
    private accumulatedTimeMs: number = 0

    update(currentTimeMs: number): void {
        if (this.lastTimestampMs === 0) {
            this.lastTimestampMs = currentTimeMs
        }
        const dtMs = currentTimeMs - this.lastTimestampMs
        this.lastTimestampMs = currentTimeMs
        if (dtMs <= 0 || dtMs > 200) return

        // Use fixed timestep to avoid jitter from variable frame rates
        this.accumulatedTimeMs += dtMs
        const fixedDtMs: number = (AvatarShaderDriver.FIXED_DT * 1000.0)

        // Check gesture completion
        this.isGestureActive(currentTimeMs)

        // Fixed timestep with max 3 steps per frame to avoid spiral of death
        let steps = 0
        while (this.accumulatedTimeMs >= fixedDtMs && steps < 3) {
            this.accumulatedTimeMs -= fixedDtMs
            steps++

            // Update springs with fixed dt
            this.mouthOpen.update(AvatarShaderDriver.FIXED_DT)
            this.mouthWidth.update(AvatarShaderDriver.FIXED_DT)
            this.browHeight.update(AvatarShaderDriver.FIXED_DT)
            this.browFurrow.update(AvatarShaderDriver.FIXED_DT)
            this.eyeOpenness.update(AvatarShaderDriver.FIXED_DT)
            this.tearAmount.update(AvatarShaderDriver.FIXED_DT)
            this.gazeX.update(AvatarShaderDriver.FIXED_DT)
            this.gazeY.update(AvatarShaderDriver.FIXED_DT)
            this.energy.update(AvatarShaderDriver.FIXED_DT)
            this.valence.update(AvatarShaderDriver.FIXED_DT)
            this.gestureHandsUp.update(AvatarShaderDriver.FIXED_DT)
            this.gestureAction.update(AvatarShaderDriver.FIXED_DT)
            this.gestureSomersault.update(AvatarShaderDriver.FIXED_DT)
            this.headYaw.update(AvatarShaderDriver.FIXED_DT)
            this.headPitch.update(AvatarShaderDriver.FIXED_DT)
            this.headOffsetX.update(AvatarShaderDriver.FIXED_DT)
            this.headOffsetY.update(AvatarShaderDriver.FIXED_DT)
            this.eyeOpennessL.update(AvatarShaderDriver.FIXED_DT)
            this.eyeOpennessR.update(AvatarShaderDriver.FIXED_DT)
            // Wink accent countdown: keep re-pinning the winking eye's spring
            // target shut while the hold lasts; the spring itself still
            // animates the close and the reopen, only the target is held.
            if (this.winkHoldMs > 0.0) {
                this.winkHoldMs -= fixedDtMs
                if (this.winkSide < 0.0) this.eyeOpennessL.setTarget(0.0)
                else if (this.winkSide > 0.0) this.eyeOpennessR.setTarget(0.0)
                if (this.winkHoldMs <= 0.0) this.winkSide = 0.0
            }
            this.accentYaw *= AvatarShaderDriver.ACCENT_DECAY
            this.accentPitch *= AvatarShaderDriver.ACCENT_DECAY
            if (Math.abs(this.accentYaw) < AvatarShaderDriver.ACCENT_EPSILON) this.accentYaw = 0.0
            if (Math.abs(this.accentPitch) < AvatarShaderDriver.ACCENT_EPSILON) this.accentPitch = 0.0
        }

        // Push uniform values to shader
        this.controller.setUniform("iState", this.energy.value)
        this.controller.setUniform("iValence", this.valence.value)
        this.controller.setUniform("iMouthOpen", this.mouthOpen.value)
        this.controller.setUniform("iMouthWidth", this.mouthWidth.value)
        this.controller.setUniform("iBrowHeight", this.browHeight.value)
        this.controller.setUniform("iBrowFurrow", this.browFurrow.value)
        this.controller.setUniform("iEyeOpenness", this.eyeOpenness.value)
        this.controller.setUniform("iTearAmount", this.tearAmount.value)
        this.controller.setUniform("iGazeX", this.gazeX.value)
        this.controller.setUniform("iGazeY", this.gazeY.value)
        this.controller.setUniform("iAudioEnergy", this.audioEnergy)
        this.controller.setUniform("iHandsUp", this.gestureHandsUp.value)
        this.controller.setUniform("iAction", this.gestureAction.value)
        this.controller.setUniform("iSomersault", this.gestureSomersault.value)
        if (this.headMotionEnabled) {
            this.controller.setUniform("iHeadYaw", this.headYaw.value + this.accentYaw)
            this.controller.setUniform("iHeadPitch", this.headPitch.value + this.accentPitch)
            this.controller.setUniform("iHeadOffsetX", this.headOffsetX.value)
            this.controller.setUniform("iHeadOffsetY", this.headOffsetY.value)
            this.controller.setUniform("iEyeOpennessL", this.eyeOpennessL.value)
            this.controller.setUniform("iEyeOpennessR", this.eyeOpennessR.value)
        }
    }

    private applyGazeTarget(gaze: GazeTarget): void {
        switch (gaze) {
            case GazeTarget.AT_USER:
                this.gazeX.setTarget(0.0)
                this.gazeY.setTarget(0.0)
                break
            case GazeTarget.AWAY:
                this.gazeX.setTarget(0.5)
                this.gazeY.setTarget(-0.2)
                break
            case GazeTarget.UP:
                this.gazeX.setTarget(0.0)
                this.gazeY.setTarget(0.6)
                break
            case GazeTarget.SCREEN:
                this.gazeX.setTarget(0.0)
                this.gazeY.setTarget(-0.3)
                break
            case GazeTarget.LEFT:
                this.gazeX.setTarget(-0.6)
                this.gazeY.setTarget(-0.2)
                break
            case GazeTarget.RIGHT:
                this.gazeX.setTarget(0.6)
                this.gazeY.setTarget(-0.2)
                break
            case GazeTarget.DOWN:
                this.gazeX.setTarget(0.0)
                this.gazeY.setTarget(-0.5)
                break
        }
    }

    private endGesture(): void {
        this.activeGesture = undefined
        this.gestureHandsUp.setTarget(0.0)
        this.gestureAction.setTarget(0.0)
        this.gestureSomersault.setTarget(0.0)
    }
}
