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
    Color,
    Column,
    Container,
    SizePolicy,
    Text,
    Alignment,
} from "arktsx.ui"
import { MascotAvatar } from 'arktsx.media'
import { rememberMutableState } from 'arkui.incremental.runtime'

/**
 * Demo tab for the MascotAvatar component.
 * Shows an interactive avatar that responds to clicks
 * and toggles between idle and active states.
 */
@memo
export function TabMascot(): void {
    const checked = rememberMutableState<boolean>(false)
    const clickCount = rememberMutableState<number>(0.0)

    Column({
        contentAlignment: Alignment.Center,
        contentGap: 20,
    }) {
        Text("MascotAvatar Demo", {
            fontSize: 20,
            color: Color.White,
        })

        // Avatar display area
        Container({
            width: 200,
            height: 200,
            backgroundColor: Color.rgb(30, 30, 46),
        }) {
            MascotAvatar(
                checked.value,
                () => {
                    clickCount.value++
                    checked.value = !checked.value
                    console.log(`[MascotDemo] Avatar clicked! count=${clickCount.value}, checked=${checked.value}`)
                }
            )
        }

        Text(`State: ${checked.value ? "Active" : "Idle"}`, {
            fontSize: 14,
            color: Color.Gray,
        })

        Text(`Clicks: ${clickCount.value}`, {
            fontSize: 14,
            color: Color.Gray,
        })
    }
}
