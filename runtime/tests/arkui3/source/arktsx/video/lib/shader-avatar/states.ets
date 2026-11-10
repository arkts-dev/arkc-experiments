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

import { AvatarExpression } from "./expressions"

export enum AvatarBehaviorState {
    IDLE,
    LISTENING,
    THINKING,
    SPEAKING,
    REACTING,
    MIRROR,
}

export enum GazeTarget {
    AT_USER,
    AWAY,
    UP,
    SCREEN,
    LEFT,
    RIGHT,
    DOWN,
}

export class BehaviorStateConfig {
    readonly state: AvatarBehaviorState
    readonly energy: number
    readonly valence: number
    readonly gaze: GazeTarget
    readonly defaultExpression: AvatarExpression
    readonly gestureIntervalMs: number

    constructor(
        state: AvatarBehaviorState,
        energy: number, valence: number,
        gaze: GazeTarget,
        defaultExpression: AvatarExpression,
        gestureIntervalMs: number
    ) {
        this.state = state
        this.energy = energy
        this.valence = valence
        this.gaze = gaze
        this.defaultExpression = defaultExpression
        this.gestureIntervalMs = gestureIntervalMs
    }

    static readonly CONFIGS: Map<AvatarBehaviorState, BehaviorStateConfig> = new Map<AvatarBehaviorState, BehaviorStateConfig>([
        [AvatarBehaviorState.IDLE, new BehaviorStateConfig(
            AvatarBehaviorState.IDLE, 0.3, 0.5, GazeTarget.AT_USER,
            AvatarExpression.NEUTRAL, 3000
        )],
        [AvatarBehaviorState.LISTENING, new BehaviorStateConfig(
            AvatarBehaviorState.LISTENING, 0.4, 0.5, GazeTarget.AT_USER,
            AvatarExpression.NEUTRAL, 4000
        )],
        [AvatarBehaviorState.THINKING, new BehaviorStateConfig(
            AvatarBehaviorState.THINKING, 0.2, 0.3, GazeTarget.UP,
            AvatarExpression.NEUTRAL, 5000
        )],
        [AvatarBehaviorState.SPEAKING, new BehaviorStateConfig(
            AvatarBehaviorState.SPEAKING, 0.7, 0.6, GazeTarget.AT_USER,
            AvatarExpression.CONFIDENT, 1500
        )],
        [AvatarBehaviorState.REACTING, new BehaviorStateConfig(
            AvatarBehaviorState.REACTING, 0.9, 0.7, GazeTarget.AT_USER,
            AvatarExpression.SURPRISED, 800
        )],
        // Externally driven (camera mirror): no auto gestures, neutral resting
        // expression — external input owns the springs.
        [AvatarBehaviorState.MIRROR, new BehaviorStateConfig(
            AvatarBehaviorState.MIRROR, 0.35, 0.55, GazeTarget.AT_USER,
            AvatarExpression.NEUTRAL, 60000
        )],
    ])

    static forState(state: AvatarBehaviorState): BehaviorStateConfig {
        const cfg = BehaviorStateConfig.CONFIGS.get(state)
        return cfg !== undefined ? cfg : BehaviorStateConfig.CONFIGS.get(AvatarBehaviorState.IDLE)!
    }
}
