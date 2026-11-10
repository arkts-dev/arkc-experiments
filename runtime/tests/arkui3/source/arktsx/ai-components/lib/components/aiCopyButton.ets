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
import {
    Container,
    IconByPathSVG,
    SvgIcons,
    AmbientTheme,
    RoundedCorners,
    systemClipboard,
} from "arktsx.ui"

/**
 * Small copy icon button that writes the given representation to the system clipboard.
 * A surface disc + high-contrast icon reads as a button (a bare level-2 icon on the
 * code background was effectively invisible).
 */
@memo
export function AiCopyButton(content: string): void {
    Container({
        width: 28,
        height: 28,
        color: AmbientTheme().colors.background.surface,
        corners: RoundedCorners.Circle,
        onClick: () => { systemClipboard().setText(content) },
    }) {
        IconByPathSVG(16, SvgIcons.Copy, { foreground: AmbientTheme().colors.foreground.level1 })
    }
}
