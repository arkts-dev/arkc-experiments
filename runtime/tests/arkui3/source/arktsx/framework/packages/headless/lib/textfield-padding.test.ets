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

// A field's padding belongs to the field, and the Row around the text area
// already applies it. When it reached the core text node as well, the node
// wrapped at (width - padding) and painted its glyphs translated by the
// padding inside a box that never included it: an indent pushed the text right
// and clipped it, cutting whole lines of code. The golden pins the padded cases
// to text that is inset once and fully drawn.

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    ApplicationContext,
    Column,
    Color,
    TextField,
    indents,
    rememberTextFieldState,
    roundedCorners,
    stroke,
} from "arktsx.ui"
import { runHeadlessTest, HeadlessTestStep, HeadlessTestOptions } from "arktsx.ui"

const CODE = "let x = 1\nif (x > 0) {\n    return x\n}"

@memo
function TextFieldPaddingApp(context: ApplicationContext) {
    Column({ contentGap: 8, padding: indents(8), backgroundColor: Color.White }) {
        // The theme's own padding, as every field gets it.
        TextField(rememberTextFieldState("Hello world"), {
            width: 260,
            fontSize: 14,
            stroke: stroke(1, Color.Red),
            corners: roundedCorners(4),
        })
        // An explicit indent: the text is inset once, and nothing is cut.
        TextField(rememberTextFieldState("Hello world"), {
            width: 260,
            fontSize: 14,
            padding: indents(24, 10),
            stroke: stroke(1, Color.Red),
            corners: roundedCorners(4),
        })
        // Indented code in a padded multiline field: the case that read as the
        // editor eating the source.
        TextField(rememberTextFieldState(CODE), {
            width: 260,
            fontSize: 14,
            multiline: true,
            padding: indents(12, 8),
            stroke: stroke(1, Color.Blue),
            corners: roundedCorners(4),
        })
    }
}

export function testTextFieldPadding(): void {
    const steps: HeadlessTestStep[] = [
        {
            name: "initial",
            action: undefined,
        },
    ]
    const options: HeadlessTestOptions = {
        testName: "textfield-padding",
        fontFiles: ["../../resources/fonts/HarmonyOS_Sans.ttf"],
        frameWidth: 320,
        frameHeight: 300,
        // Tighter than the 10% default: the regression shifts and clips a few
        // words, which moves under 2% of the pixels of this frame — a loose
        // tolerance would call the cut text a pass.
        imageDiffThreshold: 0.005,
    }
    runHeadlessTest(TextFieldPaddingApp, steps, options)
}
