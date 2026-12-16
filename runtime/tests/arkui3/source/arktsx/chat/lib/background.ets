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
import {
    AmbientTheme,
    Color,
    Component,
    Container,
    CurrentWindowHeight,
    CurrentWindowWidth,
    RoundedCorners,
    opacity,
} from 'arktsx.ui'
import {
    countAnimation,
    rememberAnimatedState,
} from 'arkui.incremental.runtime'

// Position helper for decorative background elements
function getPos(w: number, p: number) {
    return w / 100 * p
}

// Animation helper for decorative background elements
@memo
function AnimationFromTimerValue(period: int): number {
    return (rememberAnimatedState(() => countAnimation(period), true).value).toDouble() * Math.PI / 180
}

@memo
export function BackgroundViewArk(): void {
        Container({
            color: Color.Transparent,
        })
}

@memo
export function BackgroundView(): void {
    Container({ filters: opacity(0.2).blur(50) }) {
        Component({ color: Color.Transparent }) {
            const slowMotion = 1
            Component({
                color: Color.create(0xFF45F6),
                widthSpec: '30%',
                heightSpec: '70%',
                corners: RoundedCorners.Circle,
                x: getPos(CurrentWindowWidth(), -6) + 30 * Math.cos(AnimationFromTimerValue(20 * slowMotion)).toFloat(),
                y: getPos(CurrentWindowHeight(), 1) + 50 * Math.sin(AnimationFromTimerValue(20 * slowMotion)).toFloat(),
            })
        }
        Component({ color: Color.Transparent }) {
            const slowMotion = 2
            Component({
                color: Color.create(0xFF00D0),
                widthSpec: '70%',
                heightSpec: '90%',
                corners: RoundedCorners.Circle,
                x: getPos(CurrentWindowWidth(), 40) + 70 * Math.cos(AnimationFromTimerValue(10 * slowMotion)).toFloat(),
                y: getPos(CurrentWindowHeight(), 1) + 50 * Math.sin(AnimationFromTimerValue(30 * slowMotion)).toFloat(),
            })
        }
        Component({ color: Color.Transparent }) {
            const slowMotion = 1
            Component({
                color: Color.create(0x00FFC8),
                widthSpec: '90%',
                heightSpec: '60%',
                corners: RoundedCorners.Circle,
                x: getPos(CurrentWindowWidth(), 30) + 70 * Math.cos(AnimationFromTimerValue(6 * slowMotion)).toFloat(),
                y: getPos(CurrentWindowHeight(), 10) + 80 * Math.sin(AnimationFromTimerValue(10 * slowMotion)).toFloat(),
            })
        }
        Component({ color: Color.Transparent }) {
            const slowMotion = 1
            Component({
                color: Color.create(0x2CA0FF),
                widthSpec: '70%',
                heightSpec: '60%',
                corners: RoundedCorners.Circle,
                x: getPos(CurrentWindowWidth(), -10) + 50 * Math.cos(AnimationFromTimerValue(20 * slowMotion)).toFloat(),
                y: getPos(CurrentWindowHeight(), 40) + 70 * Math.sin(AnimationFromTimerValue(20 * slowMotion)).toFloat(),
            })
        }
        Component({ color: Color.Transparent }) {
            const slowMotion = 1
            Component({
                color: Color.create(0x32FF70),
                widthSpec: '40%',
                heightSpec: '50%',
                corners: RoundedCorners.Circle,
                x: getPos(CurrentWindowWidth(), 50) + 60 * Math.cos(-AnimationFromTimerValue(10 * slowMotion)).toFloat(),
                y: getPos(CurrentWindowHeight(), 40) + 70 * Math.sin(-AnimationFromTimerValue(10 * slowMotion)).toFloat(),
            })
        }
        Component({ color: Color.Transparent }) {
            const slowMotion = 1
            Component({
                color: Color.create(0xFF6DF8),
                widthSpec: '70%',
                heightSpec: '40%',
                corners: RoundedCorners.Circle,
                x: getPos(CurrentWindowWidth(), 20) + 100 * Math.cos(-AnimationFromTimerValue(10 * slowMotion)).toFloat(),
                y: getPos(CurrentWindowHeight(), 30) + 100 * Math.sin(-AnimationFromTimerValue(10 * slowMotion)).toFloat(),
            })
        }
    }
}
