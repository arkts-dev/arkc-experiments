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

import { memo } from "arkui.incremental.runtime.annotations"
import {
    Alignment,
    Color,
    Column,
    Container,
    getGraspProxyEnv,
    HorizontalAlignment,
    SizePolicy,
    Text,
} from "arktsx.ui"
import {
    deckOf,
    PresoDeck,
    RunPresentation,
    slideOf,
    SlideTransitionKind,
} from "../lib/index"

// Three visually-distinct slides so the transition is unambiguous frame to
// frame. Full-bleed background + a giant index makes the entering/exiting
// view's offset obvious in a screenshot.

@memo
function Slide0(): void {
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.Center,
        contentHorizontalAlignment: HorizontalAlignment.Center,
        backgroundColor: Color.rgb(150, 40, 40),
    }) {
        Text("SLIDE 0", { fontSize: 140, color: Color.White })
    }
}

@memo
function Slide1(): void {
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.Center,
        contentHorizontalAlignment: HorizontalAlignment.Center,
        backgroundColor: Color.rgb(40, 150, 60),
    }) {
        Text("SLIDE 1", { fontSize: 140, color: Color.White })
    }
}

@memo
function Slide2(): void {
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        alignment: Alignment.Center,
        contentHorizontalAlignment: HorizontalAlignment.Center,
        backgroundColor: Color.rgb(40, 70, 160),
    }) {
        Text("SLIDE 2", { fontSize: 140, color: Color.White })
    }
}

const deck: PresoDeck = deckOf("headless transition", [
    slideOf("s0", "Slide 0", Slide0),
    slideOf("s1", "Slide 1", Slide1),
    slideOf("s2", "Slide 2", Slide2),
])

export function main(): void {
    RunPresentation(deck, {
        transition: SlideTransitionKind.Slide,
        tapToAdvance: true,
        showSlideNumber: false,
        graspUrl: getGraspProxyEnv() ?? "arkts-preso-transition@localhost:4001",
    })
}
