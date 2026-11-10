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

import { systemPrompt as a2uiSystemPrompt } from 'arktsx.a2ui'

export function buildPrompt(
    surfaceId: string,
    userMessage: string,
    isA2UI: boolean
): string {
    if (!isA2UI) {
        return userMessage
    }
    return a2uiSystemPrompt.replace(new RegExp('{surfaceId}', 'g'), surfaceId) + 'User request:' + userMessage
}
