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
import { DynamicString, currentDynamicValueResolver } from "arktsx.a2ui"

// String-field resolution shared by billboard components. Literal strings are
// returned as-is — no resolver context needed — so components render both
// inside surfaces (dynamic bindings via the surface resolver) and standalone
// (attract screen, previews) where no resolver scope exists.

@memo
export function resolveStringField(value: DynamicString | undefined): string {
    if (value === undefined) return ""
    if (typeof value === "string") return value as string
    const binding: DynamicString = value!
    return currentDynamicValueResolver().resolveDynamicString(binding) ?? ""
}
