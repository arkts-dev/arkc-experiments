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
import { contextLocal, contextLocalScope } from "arkui.incremental.runtime"
import { InternalNamedStates } from "./names"

/**
 * Wraps user-defined content and marks the `disabled` context state as disabled.
 * @param content - a content to be wrapped
 * @param disabled - optional parameter to change the `disabled` context state on-fly
 * @see CheckBox
 * @see RadioButton
 */
@memo
export function withDisabledContext(
    @memo
    content: () => void,
    disabled: boolean = true
): void {
    contextLocalScope(InternalNamedStates.DISABLED, disabled, content)
}

/**
 * Wraps user-defined content and marks the `disabled` context state as enabled.
 * @param content - a content to be wrapped
 * @param enabled - optional parameter to change the `disabled` context state on-fly
 * @see CheckBox
 * @see RadioButton
 */
@memo
export function withEnabledContext(
    @memo
    content: () => void,
    enabled: boolean = true
): void {
    contextLocalScope(InternalNamedStates.DISABLED, !enabled, content)
}

/**
 * @returns a value of the `disabled` context state or `false` if it does not exist
 */
@memo
export function isContextDisabled(): boolean {
    return contextLocal<boolean>(InternalNamedStates.DISABLED)?.value ?? false
}

/**
 * @returns a value of the `enabled` context state or `true` if it does not exist
 */
@memo
export function isContextEnabled(): boolean {
    return !isContextDisabled()
}
