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
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { memo } from 'arkui.incremental.runtime.annotations'
import { Column, Row, Color, Text, SizePolicy, RoundedCorners, Button,
         ButtonCornersType, ButtonViewType, ButtonSizeType, indents, ZStack, Alignment, tr,
         ScrollableColumn } from "arktsx.ui"
import { ShaderCanvas } from "arktsx.video"
import { AvatarBehaviorController } from "arktsx.video"
import { IDLE_PLAYING } from "arktsx.video"
import { AvatarColorScheme } from "arktsx.video"
import { HeadCircle, EyesGaze, BodyRound, ChestCore, Neck, ArmsSimple, AntennaBall, SpaceBackground } from "arktsx.video"
import { GroundGlow, ParticleOrbit, HeadGlow } from "arktsx.video"
import { Mouth, Eyebrows } from "arktsx.video"
import { AvatarBehaviorState } from "arktsx.video"
import { AvatarExpression } from "arktsx.video"
import { remember, rememberMutableState, Repeat } from "arkui.incremental.runtime"
import { Platform } from "arktsx.graphics"
import { Title, Title3 } from "../utils/headers"

class StateButton {
    readonly key: string
    readonly state: AvatarBehaviorState
    constructor(key: string, state: AvatarBehaviorState) {
        this.key = key
        this.state = state
    }
}

class ExprButton {
    readonly key: string
    readonly expression: AvatarExpression
    constructor(key: string, expression: AvatarExpression) {
        this.key = key
        this.expression = expression
    }
}

const BEHAVIOR_BUTTONS: StateButton[] = [
    new StateButton("avatarStateIdle", AvatarBehaviorState.IDLE),
    new StateButton("avatarStateListen", AvatarBehaviorState.LISTENING),
    new StateButton("avatarStateThink", AvatarBehaviorState.THINKING),
    new StateButton("avatarStateSpeak", AvatarBehaviorState.SPEAKING),
    new StateButton("avatarStateReact", AvatarBehaviorState.REACTING),
]

const EXPRESSION_BUTTONS: ExprButton[] = [
    new ExprButton("avatarExprNeutral", AvatarExpression.NEUTRAL),
    new ExprButton("avatarExprSmile", AvatarExpression.SMILE),
    new ExprButton("avatarExprHappy", AvatarExpression.HAPPY),
    new ExprButton("avatarExprCry", AvatarExpression.CRY),
    new ExprButton("avatarExprConcerned", AvatarExpression.CONCERNED),
    new ExprButton("avatarExprSurprised", AvatarExpression.SURPRISED),
    new ExprButton("avatarExprConfident", AvatarExpression.CONFIDENT),
    new ExprButton("avatarExprConfused", AvatarExpression.CONFUSED),
    new ExprButton("avatarExprSorry", AvatarExpression.APOLOGETIC),
]

function buildAvatar(): AvatarBehaviorController {
    return AvatarBehaviorController.fromBuilder(
        IDLE_PLAYING,
        AvatarColorScheme.ROBOT_BLUE,
        [SpaceBackground, HeadCircle, Eyebrows, EyesGaze, Mouth, BodyRound, ChestCore, Neck, ArmsSimple, AntennaBall],
        [GroundGlow, ParticleOrbit, HeadGlow],
        true, true, false
    )
}

const GESTURE_NAMES: string[] = ["wave", "nod", "shake", "hands_up", "shrug", "somersault"]

@memo
function ControlButton(textKey: string, onClick: () => void): void {
    Button({
        text: tr(textKey),
        widthPolicy: SizePolicy.Wrapped,
        padding: indents(14, 5, 14, 5),
        buttonCorners: ButtonCornersType.Rounded,
        buttonView: ButtonViewType.Filled,
        buttonSize: ButtonSizeType.Small,
        textStyle: { fontSize: 13 },
        onClick: () => onClick(),
    })
}

/**
 * Lays out `count` buttons in rows of at most `perRow` items so they never
 * overflow the available width on narrow screens.
 */
@memo
function ButtonGrid(count: int, perRow: int, @memo item: (index: int) => void): void {
    const rows = (count + perRow - 1) / perRow
    Repeat(rows, (row: int) => {
        Row({
            contentGap: 6,
            heightPolicy: SizePolicy.Wrapped,
            contentAlignment: Alignment.StartCenter,
        }) {
            Repeat(perRow, (col: int) => {
                const index = row * perRow + col
                if (index < count) {
                    item(index)
                }
            })
        }
    })
}

@memo
export function TabAvatarInteractive(): void {
    const avatar = remember(() => buildAvatar())
    const currentState = rememberMutableState<string>("avatarStateIdle")
    const currentExpr = rememberMutableState<string>("avatarExprNeutral")
    const currentGesture = rememberMutableState<string>("")

    Column({
        contentGap: 10,
        widthPolicy: SizePolicy.Stretched,
        padding: indents(16),
        contentAlignment: Alignment.CenterTop,
        color: Color.Transparent,
    }) {
        Title("avatar-interactive")
        ZStack({
            height: 280,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Fixed,
            corners: RoundedCorners.dp(8),
            clippable: true,
            backgroundColor: Color.Black,
            alignment: Alignment.CenterTop,
        }) {
            ShaderCanvas(avatar.controller, {
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Stretched,
                backgroundColor: Color.Black,
            }, (timeSeconds: number) => {
                avatar.update((timeSeconds * 1000.0).toLong().toDouble())
            })
        }

        // Unified status: state · expression · last gesture.
        Text(currentGesture.value.length > 0
            ? `${tr(currentState.value)} · ${tr(currentExpr.value)} · ${currentGesture.value}`
            : `${tr(currentState.value)} · ${tr(currentExpr.value)}`, {
            fontSize: 12,
            foreground: Color.Gray,
        })

        ScrollableColumn({
            contentGap: 10,
            color: Color.Transparent,
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
        }) {
            Title3("behaviors")
            ButtonGrid(BEHAVIOR_BUTTONS.length, Platform.isMobile() ? 3 : 5, (i: int) => {
                const btn = BEHAVIOR_BUTTONS[i]
                ControlButton(btn.key, () => { avatar.setBehaviorState(btn.state); currentState.value = btn.key })
            })

            Title3("expressions")
            ButtonGrid(EXPRESSION_BUTTONS.length, Platform.isMobile() ? 3 : 5, (i: int) => {
                const btn = EXPRESSION_BUTTONS[i]
                ControlButton(btn.key, () => { avatar.express(btn.expression); currentExpr.value = btn.key })
            })

            Title3("gestures")
            ButtonGrid(GESTURE_NAMES.length, Platform.isMobile() ? 3 : 6, (i: int) => {
                const name = GESTURE_NAMES[i]
                const key = "gesture" + name
                const gestureLabel = tr(key)
                ControlButton(key, () => {
                    avatar.gesture(name);
                    currentGesture.value = gestureLabel
                })
            })
        }
    }
}
