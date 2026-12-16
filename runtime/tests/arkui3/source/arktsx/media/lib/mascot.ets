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
    ShaderController,
    ShaderAvatarBuilder,
    AvatarColorScheme,
    IDLE_PLAYING,
    SpaceBackground,
    HeadCircle,
    Eyebrows,
    EyesGaze,
    Mouth,
    BodyRound,
    ChestCore,
    Neck,
    ArmsSimple,
    AntennaBall,
    GroundGlow,
    ParticleOrbit,
    HeadGlow,
    ShaderCanvas
} from 'arktsx.video'
import {
    remember,
    MutableState,
    rememberMutableState,
} from 'arkui.incremental.runtime'
import {
    SizePolicy,
    Container,
    Color,
    Style,
    ThemeStyle,
    UseStyle
} from "arktsx.ui"

class AvatarAnimState {
    smoothState: number = 0.0
    private handsUpUntil: number = 0

    triggerHandsUp(timeMs: number): void {
        this.handsUpUntil = timeMs + 1200
    }

    getHandsUpAmount(timeMs: number): number {
        if (timeMs >= this.handsUpUntil) return 0.0
        const remaining = this.handsUpUntil - timeMs
        const progress = 1.0 - remaining / 1200.0
        if (progress < 0.15) return progress / 0.15
        if (progress > 0.7) return (1.0 - progress) / 0.3
        return 1.0
    }
}

function createAvatarController(): ShaderController {
    const source = new ShaderAvatarBuilder()
        .setBehavior(IDLE_PLAYING)
        .setColorScheme(AvatarColorScheme.ROBOT_BLUE)
        .addPart(SpaceBackground)
        .addPart(HeadCircle)
        .addPart(Eyebrows)
        .addPart(EyesGaze)
        .addPart(Mouth)
        .addPart(BodyRound)
        .addPart(ChestCore)
        .addPart(Neck)
        .addPart(ArmsSimple)
        .addPart(AntennaBall)
        .addEffect(GroundGlow)
        .addEffect(ParticleOrbit)
        .addEffect(HeadGlow)
        .withProgressRing(true)
        .build()
    source.setFloat("iState", 0.0)
    source.setFloat("iHandsUp", 0.0)
    source.setFloat("iProgress", 0.0)
    return new ShaderController(source)
}

@memo
export function MascotAvatar(
    checked: boolean,
    handleClick: () => void,
    style?: Style
): void {
    const avatarCtrl: ShaderController = remember(() => createAvatarController())
    const avatarAnim: AvatarAnimState = remember(() => new AvatarAnimState())
    let lastTime: MutableState<number> = rememberMutableState<number>(0.0)
    Container(ThemeStyle("Avatar")) {
        UseStyle(style)
        UseStyle({
            onClick: () => {
                avatarAnim.triggerHandsUp(avatarCtrl.timeMs.toDouble())
                handleClick()
            },
        })
        ShaderCanvas(avatarCtrl, {
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            backgroundColor: Color.Black
        },
            (timeSeconds: number) => {
                const timeMs: long = avatarCtrl.timeMs
                const hu: number = avatarAnim.getHandsUpAmount(timeMs.toDouble())
                avatarCtrl.setUniform("iHandsUp", hu)
                const target: number = checked ? 1.0 : 0.0
                const dt: number = lastTime.value > 0.0 ? Math.min(timeSeconds - lastTime.value, 0.1) : 0.016
                lastTime.value = timeSeconds
                const smoothRate: number = 0.07
                avatarAnim.smoothState += (target - avatarAnim.smoothState) * (1.0 - Math.pow(1.0 - smoothRate, dt * 60.0))
                avatarCtrl.setUniform("iState", avatarAnim.smoothState)

                // Spinning indicator when checked, nothing otherwise
                avatarCtrl.setUniform("iProgress", checked ? -1.0 : 0.0)
            }
        )
    }
}