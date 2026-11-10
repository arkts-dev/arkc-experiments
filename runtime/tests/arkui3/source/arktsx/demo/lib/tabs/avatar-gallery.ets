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

import { memo } from 'arkui.incremental.runtime.annotations'
import { Column, Row, Container, Color, Text, SizePolicy, RoundedCorners, ZStack, Alignment, tr } from "arktsx.ui"
import { ShaderCanvas, ShaderController } from "arktsx.video"
import { ShaderAvatarBuilder, AvatarColorScheme } from "arktsx.video"
import { IDLE_PLAYING, IDLE_SIMPLE } from "arktsx.video"
import { HeadCircle, HeadSquare, HeadDiamond, VisorBand, EyesDot, EyesVisorGlow, SpaceBackground } from "arktsx.video"
import { BodyRound, BodySlim, ChestCore, Neck, ArmsSimple, AntennaBall } from "arktsx.video"
import { Horns, EarsRound } from "arktsx.video"
import { GroundGlow, ParticleOrbit, HeadGlow, AnimeHeadHalo } from "arktsx.video"
import { AnimeHead, AnimeHairBack, AnimeLongHair, AnimeTwintails, AnimeHairFront } from "arktsx.video"
import { AnimeEyes, AnimeBlush, AnimeMouth, AnimeBody, AnimeLegs } from "arktsx.video"
import { remember, rememberMutableState, RepeatByArray } from "arkui.incremental.runtime"
import { Title } from "../utils/headers"

class AvatarEntry {
    readonly labelKey: string
    readonly controller: ShaderController
    readonly action: string
    readonly anime: boolean
    constructor(labelKey: string, controller: ShaderController, action: string, anime: boolean) {
        this.labelKey = labelKey
        this.controller = controller
        this.action = action
        this.anime = anime
    }
}

function buildAvatars(): AvatarEntry[] {
    return [
        new AvatarEntry("avatarClassicRobot",
            new ShaderController(
                new ShaderAvatarBuilder()
                    .setBehavior(IDLE_PLAYING)
                    .setColorScheme(AvatarColorScheme.ROBOT_BLUE)
                    .addPart(SpaceBackground)
                    .addPart(HeadCircle).addPart(VisorBand).addPart(EyesDot)
                    .addPart(BodyRound).addPart(ChestCore).addPart(Neck)
                    .addPart(ArmsSimple).addPart(AntennaBall)
                    .addEffect(GroundGlow).addEffect(ParticleOrbit).addEffect(HeadGlow)
                    .build()
            ),
            "wave",
            false
        ),
        new AvatarEntry("avatarFrostWarden",
            new ShaderController(
                new ShaderAvatarBuilder()
                    .setBehavior(IDLE_SIMPLE)
                    .setColorScheme(AvatarColorScheme.ICE_FROST)
                    .addPart(SpaceBackground)
                    .addPart(HeadSquare).addPart(EyesVisorGlow)
                    .addPart(BodySlim).addPart(Neck).addPart(ArmsSimple)
                    .addEffect(HeadGlow).addEffect(GroundGlow)
                    .build()
            ),
            "headFloat",
            false
        ),
        new AvatarEntry("avatarLavaBeast",
            new ShaderController(
                new ShaderAvatarBuilder()
                    .setBehavior(IDLE_PLAYING)
                    .setColorScheme(AvatarColorScheme.LAVA_RED)
                    .addPart(SpaceBackground)
                    .addPart(HeadDiamond).addPart(EyesVisorGlow)
                    .addPart(BodyRound).addPart(Neck).addPart(ArmsSimple)
                    .addPart(Horns)
                    .addEffect(HeadGlow).addEffect(ParticleOrbit)
                    .build()
            ),
            "handsUp",
            false
        ),
        new AvatarEntry("avatarRoyalSentinel",
            new ShaderController(
                new ShaderAvatarBuilder()
                    .setBehavior(IDLE_SIMPLE)
                    .setColorScheme(AvatarColorScheme.GOLD_ROYAL)
                    .addPart(SpaceBackground)
                    .addPart(HeadCircle).addPart(VisorBand).addPart(EyesDot)
                    .addPart(BodyRound).addPart(ChestCore).addPart(Neck)
                    .addPart(ArmsSimple).addPart(AntennaBall).addPart(EarsRound)
                    .addEffect(GroundGlow).addEffect(ParticleOrbit).addEffect(HeadGlow)
                    .build()
            ),
            "closeEyes",
            false
        ),
        new AvatarEntry("avatarForestSpirit",
            new ShaderController(
                new ShaderAvatarBuilder()
                    .setBehavior(IDLE_PLAYING)
                    .setColorScheme(AvatarColorScheme.NATURE_GREEN)
                    .addPart(SpaceBackground)
                    .addPart(HeadCircle).addPart(EyesDot)
                    .addPart(BodySlim).addPart(Neck).addPart(ArmsSimple)
                    .addPart(EarsRound)
                    .addEffect(GroundGlow).addEffect(HeadGlow)
                    .build()
            ),
            "somersault",
            false
        ),
        new AvatarEntry("avatarNeonPhantom",
            new ShaderController(
                new ShaderAvatarBuilder()
                    .setBehavior(IDLE_PLAYING)
                    .setColorScheme(AvatarColorScheme.NEON_CYBER)
                    .addPart(SpaceBackground)
                    .addPart(HeadSquare).addPart(EyesVisorGlow)
                    .addPart(BodySlim).addPart(Neck).addPart(ArmsSimple)
                    .addPart(Horns)
                    .addEffect(HeadGlow).addEffect(ParticleOrbit)
                    .build()
            ),
            "stretcher",
            false
        ),
        new AvatarEntry("avatarAnimeSakura",
            new ShaderController(
                new ShaderAvatarBuilder()
                    .setBehavior(IDLE_SIMPLE)
                    .setColorScheme(AvatarColorScheme.ANIME_SAKURA)
                    .addPart(AnimeHead).addPart(AnimeHairBack).addPart(AnimeTwintails)
                    .addPart(AnimeHairFront).addPart(AnimeEyes).addPart(AnimeBlush)
                    .addPart(AnimeMouth).addPart(AnimeBody).addPart(AnimeLegs)
                    .addPart(ArmsSimple)
                    .addEffect(AnimeHeadHalo)
                    .build()
            ),
            "wave",
            true
        ),
        new AvatarEntry("avatarAnimeMidnight",
            new ShaderController(
                new ShaderAvatarBuilder()
                    .setBehavior(IDLE_SIMPLE)
                    .setColorScheme(AvatarColorScheme.ANIME_MIDNIGHT)
                    .addPart(AnimeHead).addPart(AnimeHairBack).addPart(AnimeLongHair)
                    .addPart(AnimeHairFront).addPart(AnimeEyes).addPart(AnimeBlush)
                    .addPart(AnimeMouth).addPart(AnimeBody).addPart(AnimeLegs)
                    .addPart(ArmsSimple)
                    .addEffect(AnimeHeadHalo)
                    .build()
            ),
            "somersault",
            true
        ),
    ]
}

@memo
export function TabAvatarGallery(): void {
    const avatars = buildAvatars()
    const activeIndex = rememberMutableState<number>(-1)

    Column({
        contentGap: 6,
        widthPolicy: SizePolicy.Stretched,
    }) {
        Title("avatars-gallery")

        RepeatByArray([0, 1, 2, 3],
            (row: int) => row,
            (row: int) => {
                Row({ contentGap: 6, widthPolicy: SizePolicy.Stretched }) {
                    RepeatByArray([0, 1],
                        (col: int) => row * 2 + col,
                        (col: int) => {
                            const idx = row * 2 + col
                            const avatar = avatars[idx]
                            Column({
                                contentGap: 4,
                                widthPolicy: SizePolicy.Stretched,
                            }) {
                                ZStack({
                                    height: 220,
                                    widthPolicy: SizePolicy.Stretched,
                                    heightPolicy: SizePolicy.Fixed,
                                    corners: RoundedCorners.dp(8),
                                    clippable: true,
                                    backgroundColor: Color.Transparent,
                                    alignment: Alignment.TopRight,
                                    onClick: () => {
                                        activeIndex.value = activeIndex.value === idx ? -1 : idx
                                    },
                                }) {
                                    // back layer: the avatar shader canvas fills the card
                                    ShaderCanvas(avatar.controller, {
                                        widthPolicy: SizePolicy.Stretched,
                                        heightPolicy: SizePolicy.Stretched,
                                        backgroundColor: Color.Transparent,
                                    }, (timeSeconds: number) => {
                                        applyAction(avatar, idx, activeIndex.value)
                                    })
                                    // front layer: a "selected" badge overlay when this avatar is active
                                    if (activeIndex.value === idx) {
                                        Container({
                                            width: 28,
                                            height: 28,
                                            corners: RoundedCorners.Circle,
                                            backgroundColor: Color.DeepSkyBlue,
                                            alignment: Alignment.Center,
                                        }) {
                                            Text("✓", { fontSize: 16, foreground: Color.White })
                                        }
                                    }
                                }
                                Text(tr(avatar.labelKey), { fontSize: 12, foreground: Color.Gray })
                            }
                        })
                }
            })
    }
}

function applyAction(avatar: AvatarEntry, idx: number, activeIdx: number): void {
    const isActive = activeIdx === idx
    const hands = isActive ? 1.0 : 0.0
    const action = isActive ? 1.0 : 0.0

    if (avatar.anime) {
        // Neutral expression state (the gallery does not drive expressions,
        // so the anime eyes would otherwise render with unset uniforms)
        avatar.controller.setUniform("iEyeOpenness", 1.0)
        avatar.controller.setUniform("iGazeX", 0.0)
        avatar.controller.setUniform("iGazeY", 0.0)
        avatar.controller.setUniform("iTearAmount", 0.0)
        avatar.controller.setUniform("iMouthOpen", 0.0)
        avatar.controller.setUniform("iMouthWidth", 0.0)
    }

    switch (avatar.action) {
        case "wave":
            avatar.controller.setUniform("iHandsUp", isActive ? 0.5 : 0.0)
            avatar.controller.setUniform("iAction", 0.0)
            avatar.controller.setUniform("iSomersault", 0.0)
            break
        case "handsUp":
            avatar.controller.setUniform("iHandsUp", hands)
            avatar.controller.setUniform("iAction", 0.0)
            avatar.controller.setUniform("iSomersault", 0.0)
            break
        case "headFloat":
            avatar.controller.setUniform("iHandsUp", 0.0)
            avatar.controller.setUniform("iAction", action)
            avatar.controller.setUniform("iSomersault", 0.0)
            break
        case "closeEyes":
            avatar.controller.setUniform("iHandsUp", 0.0)
            avatar.controller.setUniform("iAction", isActive ? 0.8 : 0.0)
            avatar.controller.setUniform("iSomersault", 0.0)
            break
        case "allAction":
            avatar.controller.setUniform("iHandsUp", hands)
            avatar.controller.setUniform("iAction", action)
            avatar.controller.setUniform("iSomersault", 0.0)
            break
        case "somersault":
            avatar.controller.setUniform("iHandsUp", 0.0)
            avatar.controller.setUniform("iAction", 0.0)
            avatar.controller.setUniform("iSomersault", action)
            break
        case "stretcher":
            avatar.controller.setUniform("iHandsUp", 0.0)
            avatar.controller.setUniform("iAction", action)
            avatar.controller.setUniform("iSomersault", 0.0)
            break
        default:
            break
    }
}
