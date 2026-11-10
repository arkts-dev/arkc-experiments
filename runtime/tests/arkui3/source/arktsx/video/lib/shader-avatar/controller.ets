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
import { ShaderAvatarBuilder } from "./builder"
import { AvatarColorScheme } from "./colors"
import { AvatarBehavior } from "./behaviors"
import { AvatarPart } from "./parts"
import { AvatarEffect } from "./effects"
import { AvatarBehaviorState, BehaviorStateConfig, GazeTarget } from "./states"
import { AvatarExpression } from "./expressions"
import { AvatarGesture } from "./gestures"
import { AvatarShaderDriver } from "./driver"

export class AvatarBehaviorController {
    private driver: AvatarShaderDriver
    private gestureQueue: AvatarGesture[] = []
    private nextAutoGestureMs: number = 0
    private timeMs: number = 0

    readonly controller: ShaderController

    constructor(controller: ShaderController) {
        this.controller = controller
        this.driver = new AvatarShaderDriver(controller)
    }

    static fromBuilder(
        behavior: AvatarBehavior,
        scheme: AvatarColorScheme,
        parts: AvatarPart[],
        effects: AvatarEffect[],
        includeExpression: boolean = true,
        includeGaze: boolean = true,
        includeSpeech: boolean = true,
        includeHeadMotion: boolean = false
    ): AvatarBehaviorController {
        let builder = new ShaderAvatarBuilder()
            .setBehavior(behavior)
            .setColorScheme(scheme)
            .withExpression(includeExpression)
            .withGaze(includeGaze)
            .withSpeech(includeSpeech)
            .withHeadMotion(includeHeadMotion)
        for (const part of parts) {
            builder = builder.addPart(part)
        }
        for (const effect of effects) {
            builder = builder.addEffect(effect)
        }
        const ctrl = new ShaderController(builder.build())
        const controller = new AvatarBehaviorController(ctrl)
        if (includeHeadMotion) {
            controller.driver.setHeadMotionEnabled(true)
        }
        return controller
    }

    setBehaviorState(state: AvatarBehaviorState): void {
        this.driver.setBehaviorState(state)
        const config = BehaviorStateConfig.forState(state)
        this.scheduleNextAutoGesture(config.gestureIntervalMs)
    }

    express(expression: AvatarExpression, intensity: number = 1.0): void {
        this.driver.setExpression(expression, intensity)
    }

    gesture(name: string): void {
        const g = AvatarGesture.getByName(name)
        if (g !== undefined) {
            this.gestureQueue.push(g)
        }
    }

    setAudioEnergy(energy: number): void {
        this.driver.setAudioEnergy(energy)
    }

    setGazeTarget(gaze: GazeTarget): void {
        this.driver.setGazeTarget(gaze)
    }

    setGazeDirection(x: number, y: number): void {
        this.driver.setGazeDirection(x, y)
    }

    setHeadMotion(yaw: number, pitch: number, offsetX: number, offsetY: number): void {
        this.driver.setHeadMotion(yaw, pitch, offsetX, offsetY)
    }

    // Discrete-gesture head accent (nod/shake): a fast decaying overlay on
    // the mirrored head pose, landing the step the gesture fires.
    setGestureAccent(yaw: number, pitch: number): void {
        this.driver.setGestureAccent(yaw, pitch)
    }

    setEyeOpenness(openness: number): void {
        this.driver.setEyeOpenness(openness)
    }

    setEyesOpenness(left: number, right: number): void {
        this.driver.setEyesOpenness(left, right)
    }

    // Wink accent: hold the winking avatar eye shut briefly past the CV
    // samples that saw it (-1 = left, +1 = right).
    setWinkAccent(side: number): void {
        this.driver.setWinkAccent(side)
    }

    setMouth(width: number, open: number): void {
        this.driver.setMouth(width, open)
    }

    private closed: boolean = false

    close(): void {
        this.closed = true
    }

    update(timeMs: number): void {
        if (this.closed) return
        this.timeMs = timeMs

        // Process gesture queue
        if (!this.driver.isGestureActive(timeMs) && this.gestureQueue.length > 0) {
            const next = this.gestureQueue.shift()!
            this.driver.startGesture(next, timeMs)
        }

        // Auto-gesture scheduling
        if (this.timeMs >= this.nextAutoGestureMs && !this.driver.isGestureActive(timeMs)) {
            this.triggerAutoGesture()
            const config = BehaviorStateConfig.forState(this.driver.behaviorState)
            this.scheduleNextAutoGesture(config.gestureIntervalMs)
        }

        this.driver.update(timeMs)
    }

    get state(): AvatarBehaviorState {
        return this.driver.behaviorState
    }

    get currentExpression(): AvatarExpression {
        return this.driver.expression
    }

    private scheduleNextAutoGesture(intervalMs: number): void {
        const jitter = Math.random() * intervalMs * 0.4 - intervalMs * 0.2
        this.nextAutoGestureMs = this.timeMs + intervalMs + jitter
    }

    private triggerAutoGesture(): void {
        const state = this.driver.behaviorState
        const pool = this.autoGesturePool(state)
        if (pool.length > 0) {
            const idx = Math.floor(Math.random() * pool.length).toInt()
            this.driver.startGesture(pool[idx], this.timeMs)
        }
    }

    private autoGesturePool(state: AvatarBehaviorState): AvatarGesture[] {
        switch (state) {
            case AvatarBehaviorState.IDLE:
                return [AvatarGesture.NOD, AvatarGesture.SHRUG]
            case AvatarBehaviorState.LISTENING:
                return [AvatarGesture.NOD]
            case AvatarBehaviorState.SPEAKING:
                return [AvatarGesture.WAVE, AvatarGesture.HANDS_UP, AvatarGesture.SHRUG]
            case AvatarBehaviorState.THINKING:
                return [AvatarGesture.THINK_POSE]
            case AvatarBehaviorState.REACTING:
                return [AvatarGesture.WAVE, AvatarGesture.HANDS_UP]
            default:
                return []
        }
    }
}
