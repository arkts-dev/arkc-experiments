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
    ApplicationContext,
    ApplicationControl,
    Color,
    Column,
    Container,
    Text,
    Layer,
    Alignment,
    SizePolicy,
    indents,
    RoundedCorners,
    RunApplication,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep } from "arktsx.ui"
import { rememberMutableState } from "arkui.incremental.runtime"

@memo
function LayerTestApp(context: ApplicationContext) {
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
    }) {
        Text("Base Layer", { fontSize: 14 })
    }

    Layer({}, () => {
        Container({
            color: Color.Black.withAlpha(180),
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            alignment: Alignment.Center,
        }) {
            Container({
                color: Color.White,
                width: 200,
                heightPolicy: SizePolicy.Wrapped,
                corners: RoundedCorners.dp(12),
                padding: indents(16),
            }) {
                Column({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Wrapped,
                    contentGap: 12,
                }) {
                    Text("Overlay Dialog", {
                        fontSize: 14,
                        color: Color.Black,
                    })
                    Container({
                        color: Color.Blue,
                        widthPolicy: SizePolicy.Stretched,
                        heightPolicy: SizePolicy.Fixed,
                        height: 36,
                        corners: RoundedCorners.dp(8),
                        alignment: Alignment.Center,
                    }) {
                        Text("OK", {
                            fontSize: 13,
                            color: Color.White,
                        })
                    }
                }
            }
        }
    })
}

export function testLayer(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "overlay-dialog",
            action: undefined,
        },
    ]
    runHeadlessTest(LayerTestApp, steps, {
        testName: "layer",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 400,
        frameHeight: 300,
        captureSemantics: true,
    })
}
