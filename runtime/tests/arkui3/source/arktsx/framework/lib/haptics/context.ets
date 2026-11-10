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
import { Haptics } from "arktsx.haptics"
import { HapticCenter } from "./hapticCenter"
import { AmbientContext } from "../window/application"

/**
 * Get the ambient HapticCenter for the current component tree.
 *
 * Delegates to ApplicationContext.getHapticCenter(), which creates a
 * platform Haptics instance lazily on first access. Returns undefined
 * if haptics are unavailable, disabled, or not yet initialized.
 *
 * Usage in framework components:
 *   ambientHapticCenter()?.trigger(HapticScene.TAP_PRIMARY)
 */
@memo
export function ambientHapticCenter(): HapticCenter | undefined {
    return AmbientContext().getHapticCenter()
}

/**
 * Get the raw Haptics instance for the current component tree.
 *
 * Escape hatch for direct vibrator API access. Prefer ambientHapticCenter()
 * for scene-based haptic feedback with policy and throttling.
 */
@memo
export function ambientHaptics(): Haptics | undefined {
    return AmbientContext().getHapticCenter()?.raw()
}
