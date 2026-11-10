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

import { memo } from "arkui.incremental.runtime.annotations"
import { ApplicationContext, FontFamily, Theme } from "arktsx.ui"
import {
    createA2UIThemeLight,
    createA2UITypography,
    StreamSource,
    A2uiStreamHost as A2uiThemedStreamHost,
} from "arktsx.a2ui"
import { $r } from "./res/resources"

// Rendered A2UI surfaces use HarmonyOS Sans from the app resources.
// A dedicated theme instance — NOT a mutation of the shared A2UIThemeLight,
// which must keep its default typography for other consumers in the process.
// Immutable after creation. Lives here (not in main.ets) so the sweep entry
// points get the same theme font.
export const A2uiBrowserTheme: Theme = createA2UIThemeLight(
    createA2UITypography(FontFamily.fromUrl($r.fonts.harmonyOsSans)))

/** The browser's stream host: the shared host bound to the browser theme. */
@memo
export function A2uiStreamHost(app: ApplicationContext, source: StreamSource): void {
    A2uiThemedStreamHost(app, source, A2uiBrowserTheme)
}

export { StreamSource }
