/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS of ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import { SizePolicy, RoundedCorners, Container, Color, OnDispose, OnClick, OnPointerLongPress } from 'arktsx.ui'
import { ShaderCanvas } from 'arktsx.video'
import { AvatarBehaviorController } from 'arktsx.video'
import { IDLE_PLAYING } from 'arktsx.video'
import { AvatarColorScheme } from 'arktsx.video'
import { HeadCircle, EyesGaze, BodyRound, ChestCore, Neck, ArmsSimple, AntennaBall, SpaceBackground } from 'arktsx.video'
import { GroundGlow, ParticleOrbit, HeadGlow } from 'arktsx.video'
import { Mouth, Eyebrows } from 'arktsx.video'
import { AvatarBehaviorState } from 'arktsx.video'
import { AvatarExpression } from 'arktsx.video'
import { GazeTarget } from 'arktsx.video'
import {
    remember,
    rememberMutableState,
    scheduleCallback,
} from 'arkui.incremental.runtime'
import {
    CustomComponentDescriptor,
    CustomChildrenMode,
    CustomComponentRegistry,
    ComponentCommonOptions,
    currentSurfaceState,
    DynamicType,
} from 'arktsx.a2ui'
import { KeyboardModifiers, PointerEvent } from 'arktsx.graphics'

function buildAvatar(): AvatarBehaviorController {
    return AvatarBehaviorController.fromBuilder(
        IDLE_PLAYING,
        AvatarColorScheme.ROBOT_BLUE,
        [SpaceBackground, HeadCircle, Eyebrows, EyesGaze, Mouth, BodyRound, ChestCore, Neck, ArmsSimple, AntennaBall],
        [GroundGlow, ParticleOrbit, HeadGlow],
        true, true, false
    )
}

function parseBehaviorState(name: string): AvatarBehaviorState {
    switch (name) {
        case "listening": return AvatarBehaviorState.LISTENING
        case "thinking": return AvatarBehaviorState.THINKING
        case "speaking": return AvatarBehaviorState.SPEAKING
        case "reacting": return AvatarBehaviorState.REACTING
        default: return AvatarBehaviorState.IDLE
    }
}

function parseExpressionWithIntensity(name: string): [AvatarExpression, number] {
    const colonIdx = name.indexOf(':')
    if (colonIdx >= 0) {
        const exprName = name.substring(0, colonIdx)
        const intensity = parseFloat(name.substring(colonIdx + 1))
        return [parseExpressionName(exprName), isNaN(intensity) ? 1.0 : Math.max(0.0, Math.min(1.0, intensity))]
    }
    return [parseExpressionName(name), 1.0]
}

function parseExpressionName(name: string): AvatarExpression {
    switch (name) {
        case "happy": return AvatarExpression.HAPPY
        case "smile": return AvatarExpression.SMILE
        case "cry": return AvatarExpression.CRY
        case "concerned": return AvatarExpression.CONCERNED
        case "surprised": return AvatarExpression.SURPRISED
        case "confident": return AvatarExpression.CONFIDENT
        case "confused": return AvatarExpression.CONFUSED
        case "apologetic": return AvatarExpression.APOLOGETIC
        default: return AvatarExpression.NEUTRAL
    }
}

function parseExpression(name: string): AvatarExpression {
    return parseExpressionWithIntensity(name)[0]
}

function applyGaze(avatar: AvatarBehaviorController, value: string): void {
    switch (value) {
        case "user": avatar.setGazeTarget(GazeTarget.AT_USER); return
        case "left": avatar.setGazeTarget(GazeTarget.LEFT); return
        case "right": avatar.setGazeTarget(GazeTarget.RIGHT); return
        case "up": avatar.setGazeTarget(GazeTarget.UP); return
        case "down": avatar.setGazeTarget(GazeTarget.DOWN); return
        case "screen": avatar.setGazeTarget(GazeTarget.SCREEN); return
        case "away": avatar.setGazeTarget(GazeTarget.AWAY); return
    }
    // Parse "x:y" format for arbitrary gaze direction
    const colonIdx = value.indexOf(':')
    if (colonIdx >= 0) {
        const x = parseFloat(value.substring(0, colonIdx))
        const y = parseFloat(value.substring(colonIdx + 1))
        if (!isNaN(x) && !isNaN(y)) {
            avatar.setGazeDirection(
                Math.max(-1.0, Math.min(1.0, x)),
                Math.max(-1.0, Math.min(1.0, y))
            )
        }
    }
}

@memo
function AvatarWidgetRender(props: ComponentCommonOptions, @memo content?: () => void): void {
    const rawJson = props.rawJson
    const width = rawJson?.tryGetElement("width")?.asDouble() ?? 200
    const height = rawJson?.tryGetElement("height")?.asDouble() ?? 200

    const avatar = remember(() => buildAvatar())
    const currentState = rememberMutableState<string>("idle")
    const currentExpr = rememberMutableState<string>("neutral")
    const lastGesture = rememberMutableState<string>("")
    const currentGaze = rememberMutableState<string>("user")
    const surfaceState = currentSurfaceState()
    const enlarged = rememberMutableState(false)

    const basePath = `/avatar/${props.id}`

    // Read initial values from JSON props
    const initState = rawJson?.tryGetString("state") ?? "idle"
    const initExpr = rawJson?.tryGetString("expression") ?? "neutral"

    remember(() => {
        avatar.setBehaviorState(parseBehaviorState(initState))
        currentState.value = initState
        avatar.express(parseExpression(initExpr))
        currentExpr.value = initExpr
    })

    OnDispose(() => {
        avatar.close()
    })

    const toggleEnlarge = (event: PointerEvent): void => {
        if (event.modifiers.has(KeyboardModifiers.Control)) {
            enlarged.value = !enlarged.value
            event.consume()
        }
    }

    const displayWidth = enlarged.value ? Math.max(width * 2, 400) : width
    const displayHeight = enlarged.value ? Math.max(height * 2, 400) : height

    Container({
        width: displayWidth.toInt(),
        height: displayHeight.toInt(),
        widthPolicy: SizePolicy.Fixed,
        heightPolicy: SizePolicy.Fixed,
        corners: RoundedCorners.dp(enlarged.value ? 16 : 8),
        clippable: true,
        backgroundColor: Color.Black,
    }) {
        ShaderCanvas(avatar.controller, {
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            backgroundColor: Color.Black,
        }, (timeSeconds: number) => {
            // TODO: Remove this piece of slop
            const newState = surfaceState.resolveDynamicValueNonMemo(`${basePath}/state`, DynamicType.StringType) as string | undefined
            if (newState !== undefined && newState !== currentState.value) {
                currentState.value = newState
                avatar.setBehaviorState(parseBehaviorState(newState))
            }

            const newExpr = surfaceState.resolveDynamicValueNonMemo(`${basePath}/expression`, DynamicType.StringType) as string | undefined
            if (newExpr !== undefined && newExpr !== currentExpr.value) {
                currentExpr.value = newExpr
                // @SuppressWarnings("redundant-non-null-assertion")
                const parsed = parseExpressionWithIntensity(newExpr!)
                avatar.express(parsed[0], parsed[1])
            }

            const gesture = surfaceState.resolveDynamicValueNonMemo(`${basePath}/gesture`, DynamicType.StringType) as string | undefined
            if (gesture !== undefined && gesture.length > 0 && gesture !== lastGesture.value) {
                lastGesture.value = gesture
                avatar.gesture(gesture)
                scheduleCallback(() => {
                    surfaceState.setDynamicStringValue(`${basePath}/gesture`, "")
                })
            }

            const gaze = surfaceState.resolveDynamicValueNonMemo(`${basePath}/gaze`, DynamicType.StringType) as string | undefined
            if (gaze !== undefined && gaze !== currentGaze.value) {
                currentGaze.value = gaze
                // @SuppressWarnings("redundant-non-null-assertion")
                applyGaze(avatar, gaze!)
            }

            avatar.update((timeSeconds * 1000.0).toLong().toDouble())
        })
        OnClick(toggleEnlarge)
        OnPointerLongPress((_event: PointerEvent): void => {
            enlarged.value = !enlarged.value
        })
    }
}

/**
 * Register AvatarWidget as an A2UI custom component.
 */
export function registerAvatarWidget(registry: CustomComponentRegistry): void {
    registry.register(
        new CustomComponentDescriptor(
            "AvatarWidget",
            CustomChildrenMode.None,
            AvatarWidgetRender
        )
    )
}
