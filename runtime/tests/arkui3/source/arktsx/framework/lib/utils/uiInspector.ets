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

import { findNamedState, getCurrentStateManager } from 'arkui.incremental.runtime'

const UI_INSPECTOR = "ohos.koala.framework.ui.inspector"

export function uiInspectorEnabled(): boolean {
    const state = findNamedState<boolean>(UI_INSPECTOR)
    return state?.value === true
}

export function uiInspectorShow(enabled: boolean): void {
    const state = findNamedState<boolean>(UI_INSPECTOR)
    // @SuppressWarnings("implicit-truthiness")
    if (state) {
        state.value = enabled
    } else {
        getCurrentStateManager().namedState<boolean>(UI_INSPECTOR, () => enabled, true)
    }
}
