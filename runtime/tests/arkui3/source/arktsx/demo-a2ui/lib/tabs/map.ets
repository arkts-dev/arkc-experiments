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

import {
    Text,
    Row,
    Button,
    Column,
    Card,
    Divider,
    TextVariant,
    A2UIJustify,
    A2UIAlign,
    ButtonVariant,
    Action,
    MockSurface,
    DynamicValueResolver,
    A2UIMap,
} from "arktsx.a2ui"
import {
    AmbientTheme,
    Container,
    SizePolicy,
    Color,
    RoundedCorners,
    indents,
    Alignment,
} from "arktsx.ui"
import { memo } from 'arkui.incremental.runtime.annotations'

@memo
export function TabMap(): void {
    MockSurface() {
        Container({
            width: 500,
            maxHeight: 600
        }) {
            Column({
                justify: A2UIJustify.Stretch,
                align: A2UIAlign.Stretch,
            }) {
                A2UIMap({
                    tileServer: "https://tile.openstreetmap.org/{z}/{x}/{y}.png",
                    centerX: 121.4800,
                    centerY: 31.2304,
                    panEnabled: true,
                    zoomEnabled: true,
                    rotationEnabled: false
                }) {
                    TripRouteInfoCard
                }
            }
        }
    }
}

@memo
function TripRouteInfoCard() {
    Card({}) {
        Column({
            justify: A2UIJustify.SpaceBetween,
            align: A2UIAlign.Start
        }) {
            Row({
                justify: A2UIJustify.SpaceBetween,
                align: A2UIAlign.Center
            }) {
                Text({
                    text: "Recommended route",
                    variant: TextVariant.H4
                })
                Button({}) {
                    Text({
                        text: "Start",
                        variant: TextVariant.H4
                    })
                }
            }
            Text({
                text: "Distance 203.8 km || Duration: 3 hours 2 minutes",
                variant: TextVariant.H4
            })
            Text({
                text: "Route: step 1 => step 2 => step 3 => step 4",
                variant: TextVariant.Caption
            })
        }
    }
}