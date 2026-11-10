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

import { MutableState, findNamedState } from "arkui.incremental.runtime"
import { InternalNamedStates } from "./names"

/**
 * The application/system font scale (accessibility text-size multiplier).
 *
 * Defaults to 1.0 (identity) on every platform so that existing rendering is
 * unchanged. Platform launchers (OHOS/Android/iOS) may push the real system
 * font scale into the `ohos.arkui3.font.scale` named state at runtime.
 *
 * @returns the current application font scale, or 1.0 when unset
 */
export function anyFontScale(): number {
    const state = findNamedState<MutableState<number>>(InternalNamedStates.FONT_SCALE)
    const value = state?.value?.value
    return (value !== undefined && value > 0) ? value : 1.0
}
