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
 * limitations under the License.
 */

export class AvatarGesture {
    readonly name: string
    readonly durationMs: number
    readonly priority: number
    readonly handsUp: number
    readonly action: number
    readonly somersault: number

    constructor(
        name: string, durationMs: number, priority: number,
        handsUp: number, action: number, somersault: number
    ) {
        this.name = name
        this.durationMs = durationMs
        this.priority = priority
        this.handsUp = handsUp
        this.action = action
        this.somersault = somersault
    }

    static readonly WAVE: AvatarGesture = new AvatarGesture("wave", 1200, 2, 0.5, 0.0, 0.0)
    static readonly NOD: AvatarGesture = new AvatarGesture("nod", 600, 2, 0.0, 0.4, 0.0)
    static readonly SHAKE: AvatarGesture = new AvatarGesture("shake", 800, 2, 0.0, 0.6, 0.0)
    static readonly HANDS_UP: AvatarGesture = new AvatarGesture("hands_up", 1000, 2, 1.0, 0.0, 0.0)
    static readonly SHRUG: AvatarGesture = new AvatarGesture("shrug", 700, 2, 0.3, 0.3, 0.0)
    static readonly SOMERSAULT: AvatarGesture = new AvatarGesture("somersault", 2800, 2, 0.0, 0.0, 0.7)
    static readonly THINK_POSE: AvatarGesture = new AvatarGesture("think_pose", 2000, 1, 0.3, 0.1, 0.0)

    // Presenting gestures — subtle arm extension toward content direction
    static readonly PRESENT_LEFT: AvatarGesture = new AvatarGesture("present_left", 1800, 2, 0.15, 0.2, 0.0)
    static readonly PRESENT_RIGHT: AvatarGesture = new AvatarGesture("present_right", 1800, 2, 0.15, 0.2, 0.0)
    static readonly PRESENT_CENTER: AvatarGesture = new AvatarGesture("present_center", 1500, 2, 0.3, 0.15, 0.0)

    static readonly ALL: AvatarGesture[] = [
        AvatarGesture.WAVE, AvatarGesture.NOD, AvatarGesture.SHAKE,
        AvatarGesture.HANDS_UP, AvatarGesture.SHRUG, AvatarGesture.SOMERSAULT,
        AvatarGesture.THINK_POSE,
        AvatarGesture.PRESENT_LEFT, AvatarGesture.PRESENT_RIGHT, AvatarGesture.PRESENT_CENTER,
    ]

    static getByName(name: string): AvatarGesture | undefined {
        for (const g of AvatarGesture.ALL) {
            if (g.name === name) return g
        }
        return undefined
    }
}

export class QueuedGesture {
    readonly gesture: AvatarGesture
    readonly startTimeMs: number
    readonly endTimeMs: number

    constructor(gesture: AvatarGesture, startTimeMs: number) {
        this.gesture = gesture
        this.startTimeMs = startTimeMs
        this.endTimeMs = startTimeMs + gesture.durationMs
    }

    progress(currentTimeMs: number): number {
        if (currentTimeMs <= this.startTimeMs) return 0.0
        if (currentTimeMs >= this.endTimeMs) return 1.0
        return (currentTimeMs - this.startTimeMs) / this.gesture.durationMs
    }

    isActive(currentTimeMs: number): boolean {
        return currentTimeMs >= this.startTimeMs && currentTimeMs <= this.endTimeMs
    }

    isFinished(currentTimeMs: number): boolean {
        return currentTimeMs > this.endTimeMs
    }
}
