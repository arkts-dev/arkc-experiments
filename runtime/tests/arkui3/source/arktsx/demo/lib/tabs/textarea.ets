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
import { Title, Title2 } from "../utils/headers"
import {
    Alignment,
    Button,
    Color,
    Container,
    Divider,
    DividerAxis,
    indents,
    rememberTextFieldState,
    Row,
    ScrollableColumn,
    SizePolicy,
    stroke,
    Text,
    TextAlignment,
    TextField,
    TextOverflow,
    tr,
} from "arktsx.ui"
import { FontSlant, FontStyle, FontWeight, FontWidth } from "arktsx.graphics"
import { rememberMutableState } from "arkui.incremental.runtime"

@memo
export function TabTextArea(): void {
    ScrollableColumn({
        contentGap: 12,
        color: Color.Transparent,
        padding: indents(10, 0),
    }) {
        Title("textarea")

        Title2("textFields")
        DefaultTextField()
        PasswordField()
        MultilineField()

        Divider({ axis: DividerAxis.Horizontal })

        Title2("styledText")
        TextStrokeSamples()
        FontStyleSamples()
        DecorationSamples()
        AlignmentSamples()

        Divider({ axis: DividerAxis.Horizontal })

        Title2("textSizePolicies")
        TextSizePolicySamples()

        Title2("lineSpacing")
        LineSpacingSamples()

        Title2("fontWeights")
        FontWeightSamples()
        FontWidthSamples()
        FontSlantSamples()
    }
}

@memo
function DefaultTextField(): void {
    const state = rememberTextFieldState("")
    TextField(state, {
        placeholderText: "Enter some text",
        onValueCommitted: (value: string) => {
            console.log("committed: " + value)
        }
    })
}

@memo
function PasswordField(): void {
    const state = rememberTextFieldState("Password")
    const hidden = rememberMutableState(true)
    Row({ contentGap: 8, alignment: Alignment.Center, heightPolicy: SizePolicy.Wrapped }) {
        TextField(state, {
            copyable: false,
            textTransform: hidden.value
                ? ((text: string): string => "•".repeat(text.length))
                : ((text: string): string => text),
        })
        Button({
            text: hidden.value ? "Show" : "Hide",
            onClick: () => { hidden.value = !hidden.value },
        })
    }
}

@memo
function MultilineField(): void {
    const state = rememberTextFieldState("First line\nSecond line\nThird line\nFourth line\nFifth line")
    Container({ height: 100, color: Color.White, padding: indents(5) }) {
        TextField(state, {
            multiline: true,
            widthSpec: "100%",
            heightSpec: "100%",
        })
    }
}

@memo
function TextStrokeSamples(): void {
    Text(tr("textWithStroke"), {
        fontSize: 24,
        fontStyle: FontStyle.BOLD,
        textStroke: Color.Red,
        textStrokeWidth: 2,
    })
    Text(tr("anotherStyledStroke"), {
        fontSize: 20,
        textStroke: Color.Blue,
        textStrokeWidth: 3,
        color: Color.White,
    })
}

@memo
function FontStyleSamples(): void {
    Text("Normal text", { fontSize: 16 })
    Text("Bold text", { fontSize: 16, fontStyle: FontStyle.BOLD })
    Text("Italic text", { fontSize: 16, fontStyle: FontStyle.ITALIC })
    Text("Bold italic text", { fontSize: 16, fontStyle: FontStyle.BOLD_ITALIC })
}

@memo
function DecorationSamples(): void {
    Text("Underlined text", { fontSize: 16, underline: true })
    Text("Strikethrough text", { fontSize: 16, strikeThrough: true })
    Text("Letter-spaced text", { fontSize: 16, letterSpacing: 3 })
    Text("Wide line spacing\nsecond line\nthird line", { fontSize: 16, lineSpacing: 1.8 })
    Text("Red text", { fontSize: 16, color: Color.Red })
    Text("Teal text", { fontSize: 16, color: Color.Teal })
    Text("Small text", { fontSize: 10 })
    Text("Large text", { fontSize: 32 })
}

@memo
function AlignmentSamples(): void {
    Text("Centered", { widthSpec: "260", fontSize: 16, textAlign: TextAlignment.Center })
    Text("End aligned", { widthSpec: "260", fontSize: 16, textAlign: TextAlignment.End })
    Text("A long line that gets clipped with an ellipsis", {
        widthSpec: "260",
        fontSize: 16,
        oneline: true,
        maxLines: 1,
        textOverflow: TextOverflow.Ellipsis,
    })
}

// Text now wraps at the resolved box width for Fixed/Stretched so the measured
// height matches the width the paragraph is painted at (TextLayout.measure).
@memo
function TextSizePolicySamples(): void {
    // Fixed: the text node is exactly 240px wide, so a long string wraps at 240.
    Container({ sizePolicy: SizePolicy.Wrapped, stroke: stroke(1, Color.Gray), padding: indents(4) }) {
        Text("Fixed: a long sentence that wraps because the text node is exactly 240px wide.", {
            fontSize: 16,
            width: 240,
        })
    }
    // Stretched: the text fills the 240px container and wraps at its width.
    Container({ width: 240, heightPolicy: SizePolicy.Wrapped, stroke: stroke(1, Color.Gray), padding: indents(4) }) {
        Text("Stretched: a long sentence that wraps because the text stretches to the 240px container.", {
            fontSize: 16,
            widthPolicy: SizePolicy.Stretched,
        })
    }
    // Wrapped: intrinsic width — stays on a single line, no wrapping.
    Container({ sizePolicy: SizePolicy.Wrapped, stroke: stroke(1, Color.Gray), padding: indents(4) }) {
        Text("Wrapped: keeps intrinsic width.", { fontSize: 16 })
    }
}

// A line-spacing multiplier enlarges the line box beyond the tight glyph
// extent; layout now reflects the laid-out paragraph height.
@memo
function LineSpacingSamples(): void {
    Container({ width: 240, heightPolicy: SizePolicy.Wrapped, stroke: stroke(1, Color.Gray), padding: indents(4) }) {
        Text("Default 1.0x\nSecond line\nThird line", { fontSize: 16 })
    }
    Container({ width: 240, heightPolicy: SizePolicy.Wrapped, stroke: stroke(1, Color.Gray), padding: indents(4) }) {
        Text("Line spacing 1.5x\nSecond line\nThird line", { fontSize: 16, lineSpacing: 1.5 })
    }
    Container({ width: 240, heightPolicy: SizePolicy.Wrapped, stroke: stroke(1, Color.Gray), padding: indents(4) }) {
        Text("Line spacing 2.0x\nSecond line\nThird line", { fontSize: 16, lineSpacing: 2.0 })
    }
}

@memo
function FontWeightSamples(): void {
    Text("Thin 100", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.THIN) })
    Text("Light 300", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.LIGHT) })
    Text("Medium 500", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.MEDIUM) })
    Text("Semi-bold 600", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.SEMI_BOLD) })
    Text("Bold 700", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.BOLD) })
    Text("Extra-bold 800", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.EXTRA_BOLD) })
    Text("Black 900", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.BLACK) })
}

@memo
function FontWidthSamples(): void {
    Text("Condensed width", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.NORMAL, FontWidth.CONDENSED) })
    Text("Expanded width", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.NORMAL, FontWidth.EXPANDED) })
    Text("Extra-expanded width", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.NORMAL, FontWidth.EXTRA_EXPANDED) })
}

@memo
function FontSlantSamples(): void {
    Text("Upright", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.UPRIGHT) })
    Text("Italic slant", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.ITALIC) })
    Text("Oblique slant", { fontSize: 16, fontStyle: FontStyle.make(FontWeight.NORMAL, FontWidth.NORMAL, FontSlant.OBLIQUE) })
}
