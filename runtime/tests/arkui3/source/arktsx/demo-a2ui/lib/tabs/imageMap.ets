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
import { Column, Alignment, SizePolicy } from "arktsx.ui"
import {
    ImageMap,
    ImageMapOptions,
    ClickableArea,
    MockSurface,
} from "arktsx.a2ui"

// Sample menu image
const SAMPLE_MENU_URL = "https://picsum.photos/800/1200"

// Sample OCR-detected menu areas (pixel coordinates for 800×1200 image)
function px(x: number, y: number, w: number, h: number): number[][] {
    return [[x, y], [x + w, y], [x + w, y + h], [x, y + h]]
}
const SAMPLE_AREAS: ClickableArea[] = [
    { id: "0", points: px(80, 60, 640, 96) },
    { id: "1", points: px(80, 180, 280, 120) },
    { id: "2", points: px(440, 180, 280, 120) },
    { id: "3", points: px(80, 324, 280, 120) },
    { id: "4", points: px(440, 324, 280, 120) },
    { id: "5", points: px(80, 504, 640, 96) },
    { id: "6", points: px(80, 624, 280, 120) },
    { id: "7", points: px(440, 624, 280, 120) },
    { id: "8", points: px(80, 768, 280, 120) },
    { id: "9", points: px(440, 768, 280, 120) },
    { id: "10", points: px(80, 936, 640, 96) },
    { id: "11", points: px(80, 1056, 280, 120) },
    { id: "12", points: px(440, 1056, 280, 120) }
]

@memo
export function TabImageMap(): void {
    MockSurface() {
        Column({
            widthPolicy: SizePolicy.Stretched,
            heightPolicy: SizePolicy.Stretched,
            contentAlignment: Alignment.Center,
        }) {
            const options = new ImageMapOptions()
            options.id = "menu-image-map"
            options.url = SAMPLE_MENU_URL
            options.areas = SAMPLE_AREAS
            options.width = 400
            options.height = 600

            ImageMap(options)
        }
    }
}
