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
import { Row, Text, SizePolicy, CircularProgress, AmbientTheme, Alignment, Color, stroke } from "arktsx.ui"

/**
 * Indeterminate loading indicator shown while an AI component generates.
 * The theme gives CircularProgress a stroke border (the "box"), so it's
 * overridden with a zero-width transparent stroke to keep only the arc.
 */
@memo
export function AISpinner(label: string): void {
    Row({
        widthPolicy: SizePolicy.Wrapped,
        heightPolicy: SizePolicy.Wrapped,
        contentGap: 8,
        contentAlignment: Alignment.StartCenter,
    }) {
        CircularProgress(undefined, { indicatorSize: 16, trackColor: Color.Transparent, stroke: stroke(0, Color.Transparent) })
        Text(label, { fontSize: 13, textColor: AmbientTheme().colors.foreground.level3 })
    }
}
