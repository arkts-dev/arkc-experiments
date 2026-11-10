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
import {
    Alignment,
    Blockquote,
    Button,
    ButtonCornersType,
    ButtonSizeType,
    ButtonViewType,
    CircularProgress,
    Collapsible,
    Color,
    Column,
    DataType,
    Divider,
    DividerAxis,
    DropData,
    DropTarget,
    IconByPathSVG,
    ImageByPathSVG,
    indents,
    OnPointerScroll,
    Orientation,
    ProgressBar,
    QRCode,
    QuoteText,
    rememberSliderState,
    rememberToastState,
    Row,
    ScrollableColumn,
    shadow,
    SizePolicy,
    Skeleton,
    Slider,
    Spacer,
    Stepper,
    SvgIcons,
    Text,
    ToastHost,
    tr,
    UseHoverStyle,
} from "arktsx.ui"
import { FontStyle, PointerEvent } from "arktsx.graphics"
import { rememberMutableState, Repeat } from "arkui.incremental.runtime"
import { LOREM_IPSUM } from "../lorem"
import { ANIMATION_ENABLED } from "../utils/constants"
import { Title, Title2, Title3 } from "../utils/headers"

@memo
export function TabMain(): void {
    ScrollableColumn({
        contentGap: 10,
        color: Color.Transparent,
        padding: indents(10, 0)
    }) {
        Title("main")

        Title2("progress-title")
        TabProgress()

        Title2("slider")
        TabSlider()

        Title2("blockquote-title")
        TabQuote()

        Title2("newComponents")
        TabShowcase()

        Row({
            color: Color.rgb(220, 235, 255),
            height: 100,
            width: 500,
            alignment: Alignment.Center,
            padding: indents(16, 8),
        }) {
            const dropInfo = rememberMutableState<string>("")
            if (dropInfo.value.length > 0) {
                Text(dropInfo.value, { fontSize: 16 })
            } else {
                Text(tr("dropZonePlaceholder"), { fontSize: 16, color: Color.Gray })
            }
            DropTarget((event: PointerEvent, data: DropData<object> | undefined) => {
                if (data !== undefined) {
                    if (data.type === DataType.Text) {
                        dropInfo.value = tr("dropText", [data.values[0] as string])
                    } else if (data.type === DataType.Path) {
                        dropInfo.value = tr("dropFiles", [data.values.join(", ")])
                    } else {
                        dropInfo.value = tr("dropData", [data.type.toString()])
                    }
                }
            })
        }
        Divider({ axis: DividerAxis.Horizontal })
        if (ANIMATION_ENABLED) {
            Collapsible({
                //iconAfterText: true,
                padding: indents(64, 0),
                widthPolicy: SizePolicy.Stretched,
                heightPolicy: SizePolicy.Wrapped,
            }, () => {
                Text(tr("collapsible"), { fontSize: 16 })
            }, () => {
                Text(LOREM_IPSUM)
            })
        } else {
            Text(LOREM_IPSUM, { padding: indents(64, 0) })
        }

        Divider({ axis: DividerAxis.Horizontal, lineWidth: 2, padding: indents(64, 2) })
        Divider({ axis: DividerAxis.Horizontal, lineWidth: 1, padding: indents(100, 0) })

        Stepper({
            value: 5,
            minValue: 0,
            maxValue: 10,
            step: 1,
        })
        Divider({ axis: DividerAxis.Horizontal, width: 200 })
        Column({
            contentGap: 10,
            sizePolicy: SizePolicy.Wrapped
        }) {
            const count = rememberMutableState(1)
            OnPointerScroll((event: PointerEvent) => {
                const value = count.value
                if (event.deltaY > 0 && value > 1) {
                    count.value = value - 1
                } else if (event.deltaY < 0 && value < 8) {
                    count.value = value + 1
                }
            })

            Text(tr("rows", [count.value.toString()]))
            Repeat(count.value, (index: int) => {
                Row({
                    color: Color.rgba(200, 232, 100, 125),
                    padding: indents(100, 0, 0, 0),
                    alignment: Alignment.Center,
                    sizePolicy: SizePolicy.Wrapped,
                    shadow: shadow(2, Color.Black, true)
                }) {
                    Repeat(4, () => {
                        IconByPathSVG(32, SvgIcons.Star, { foreground: Color.Gold })
                    })
                    ImageByPathSVG(SvgIcons.Star, { width: 32, height: 32, foreground: Color.Gold })
                    Text("#" + index, { fontSize: 12 })
                }
            })
        }

        QRCode("deepseek.com", {
            width: 150,
            height: 150,
        })
    }
}

@memo
export function TabQuote(): void {
    Column({
        contentGap: 12,
        heightPolicy: SizePolicy.Wrapped,
        padding: indents(0, 0, 12, 0),
    }) {
        // --- Default ---
        Title3("quote-default")
        Blockquote(tr("quote-steve-jobs"))

        // --- Custom bar color ---
        Title3("quote-custom-bar-color")
        Blockquote(tr("quote-warning"),
            { barColor: Color.Orange })

        Blockquote(tr("quote-success"),
            { barColor: Color.Green })

        Blockquote(tr("quote-error"),
            { barColor: Color.Red })

        // --- Custom bar width ---
        Title3("quote-custom-bar-width")
        Blockquote(tr("quote-thin-bar"), { barWidth: 2 })
        Blockquote(tr("quote-thick-bar"), { barWidth: 8, barColor: Color.Purple })

        // --- Shorthand QuoteText alias ---
        Title3("quote-shorthand")
        QuoteText(tr("quote-alias"))
        QuoteText(tr("quote-inline"), { barColor: Color.Teal, barWidth: 5 })

        // --- Styled with custom text ---
        Title3("quote-custom-gap")
        Blockquote(tr("quote-wide-gap"),
            { barColor: Color.Purple, barWidth: 6, contentGap: 24 })

        // --- Long text ---
        Title3("quote-long")
        Blockquote(
            tr("quote-lorem"),
            { barColor: Color.SteelBlue, contentGap: 16 }
        )
    }
}

@memo
function CircularDemo(percent: number, label: string): void {
    Column({ contentGap: 4, contentAlignment: Alignment.Center, sizePolicy: SizePolicy.Wrapped }) {
        CircularProgress(percent, { indicatorSize: 48, strokeWidth: 5 })
        Text(label, { fontSize: 10, color: Color.Gray })
    }
}

@memo
function ProgressRow(percent: number, label: string): void {
    Row({ contentGap: 8, heightPolicy: SizePolicy.Wrapped, alignment: Alignment.Center }) {
        Text(label, { fontSize: 9, color: Color.Gray })
        ProgressBar(percent)
    }
}

@memo
export function TabProgress(): void {
    Column({
        contentGap: 14,
        heightPolicy: SizePolicy.Wrapped,
        padding: indents(0, 0, 12, 0),
    }) {
        // --- CircularProgress: determinate ---
        Title3("circular-determinate")
        Row({ contentGap: 16, sizePolicy: SizePolicy.Wrapped, alignment: Alignment.Center }) {
            CircularDemo(0, tr("percent-0"))
            CircularDemo(25, tr("percent-25"))
            CircularDemo(50, tr("percent-50"))
            CircularDemo(75, tr("percent-75"))
            CircularDemo(100, tr("percent-100"))
        }

        // --- CircularProgress: sizes ---
        Title3("circular-sizes")
        Row({ contentGap: 16, sizePolicy: SizePolicy.Wrapped, alignment: Alignment.Center }) {
            CircularProgress(70, { indicatorSize: 24, strokeWidth: 3 })
            CircularProgress(70, { indicatorSize: 40, strokeWidth: 4 })
            CircularProgress(70, { indicatorSize: 56, strokeWidth: 6 })
            CircularProgress(70, { indicatorSize: 72, strokeWidth: 8 })
        }

        // --- CircularProgress: custom colors ---
        Title3("circular-custom-colors")
        Row({ contentGap: 16, sizePolicy: SizePolicy.Wrapped, alignment: Alignment.Center }) {
            CircularProgress(65, {
                indicatorSize: 48, strokeWidth: 5,
                trackColor: Color.rgb(255, 230, 230), progressColor: Color.Red
            })
            CircularProgress(65, {
                indicatorSize: 48, strokeWidth: 5,
                trackColor: Color.rgb(230, 255, 230), progressColor: Color.Green
            })
            CircularProgress(65, {
                indicatorSize: 48, strokeWidth: 5,
                trackColor: Color.rgb(230, 230, 255), progressColor: Color.Orange
            })
        }

        // --- CircularProgress: indeterminate spinner ---
        Title3("circular-indeterminate")
        Row({ contentGap: 16, sizePolicy: SizePolicy.Wrapped, alignment: Alignment.Center }) {
            CircularProgress(undefined, { indicatorSize: 32, strokeWidth: 3 })
            CircularProgress(undefined, { indicatorSize: 32, strokeWidth: 3, progressColor: Color.Orange })
            CircularProgress(undefined, { indicatorSize: 48, strokeWidth: 4, progressColor: Color.Green })
            CircularProgress(undefined, { indicatorSize: 48, strokeWidth: 4, progressColor: Color.Red })
        }

        Divider({ axis: DividerAxis.Horizontal })

        // --- ProgressBar: determinate ---
        Title3("progress-determinate")
        Column({ contentGap: 8, heightPolicy: SizePolicy.Wrapped }) {
            ProgressRow(0, tr("percent-0"))
            ProgressRow(25, tr("percent-25"))
            ProgressRow(50, tr("percent-50"))
            ProgressRow(75, tr("percent-75"))
            ProgressRow(100, tr("percent-100"))
        }

        // --- ProgressBar: custom ---
        Title3("progress-custom-colors")
        Column({ contentGap: 8, heightPolicy: SizePolicy.Wrapped }) {
            ProgressBar(80, { progressColor: Color.Green, trackColor: Color.rgb(230, 255, 230) })
            ProgressBar(45, { progressColor: Color.Orange, trackColor: Color.rgb(255, 245, 230) })
            ProgressBar(15, { progressColor: Color.Red, trackColor: Color.rgb(255, 230, 230) })
        }

        // --- ProgressBar: indeterminate ---
        Title3("progress-indeterminate")
        Column({ contentGap: 8, heightPolicy: SizePolicy.Wrapped }) {
            ProgressBar(0, { indeterminate: true })
            ProgressBar(0, { indeterminate: true, progressColor: Color.Orange, height: 6 })
        }
    }
}

@memo
export function TabShowcase(): void {
    const toast = rememberToastState()
    const helloToastText = tr("helloFromArkui3")
    const longToastText = tr("thisStaysLonger")
    Column({
        contentGap: 10,
        color: Color.Transparent,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        // Toast
        Text(tr("toastNotifications"), { fontSize: 14 })
        Row({ contentGap: 8, padding: indents(0, 8), heightPolicy: SizePolicy.Wrapped }) {
            Button({
                text: tr("showToast"),
                width: 120, height: 32,
                buttonCorners: ButtonCornersType.Rounded,
                buttonView: ButtonViewType.Filled,
                buttonSize: ButtonSizeType.Small,
                onClick: (event: PointerEvent) => { toast.show(helloToastText) }
            })
            Button({
                text: tr("longToast"),
                width: 120, height: 32,
                buttonCorners: ButtonCornersType.Rounded,
                buttonView: ButtonViewType.Filled,
                buttonSize: ButtonSizeType.Small,
                onClick: (event: PointerEvent) => { toast.show(longToastText, 5000) }
            })
        }
        ToastHost(toast)

        Divider({ axis: DividerAxis.Horizontal })

        // Skeleton
        Text(tr("skeletonLoading"), { fontSize: 14 })
        Row({ contentGap: 16, padding: indents(0, 8), alignment: Alignment.Center, heightPolicy: SizePolicy.Wrapped }) {
            Skeleton({ lines: 3, width: 200, height: 60, widthPolicy: SizePolicy.Fixed })
            Skeleton({ avatar: true, lines: 2, width: 180, height: 60, widthPolicy: SizePolicy.Fixed })
            Skeleton({ card: true, width: 100, height: 120, widthPolicy: SizePolicy.Fixed })
        }

        Divider({ axis: DividerAxis.Horizontal })

        // UseHoverStyle
        Text(tr("hoverStyle"), { fontSize: 14 })
        Button({
            text: tr("hoverMe"),
            width: 120, height: 32,
            buttonCorners: ButtonCornersType.Rounded,
            buttonView: ButtonViewType.Filled,
            buttonSize: ButtonSizeType.Small,
        }, () => {
            UseHoverStyle({
                hover: { color: Color.rgb(30, 144, 255) },
                pressed: { color: Color.rgb(0, 80, 200) },
            })
        })
    }
}

@memo
export function TabSlider(): void {
    Column({ color: Color.Transparent, heightPolicy: SizePolicy.Wrapped }) {
        const sliderStateDH = rememberSliderState(50.0)
        Text(tr("defaultHorizontalSlider", [sliderStateDH.value.toString()]))
        Slider(sliderStateDH, { orientation: Orientation.Horizontal })
        const sliderStateCH = rememberSliderState(0.0)
        Spacer(10, 10)
        Text(tr("customHorizontalSlider", [sliderStateCH.value.toString()]))
        Slider(sliderStateCH, {
            start: 10,
            end: 30,
            step: 2,
            trackThickness: 40,
            thumbRadius: 13,
            orientation: Orientation.Horizontal,
            trackColor: Color.create(0xC1AFFF),
            progressColor: Color.create(0x9A7DD4),
            thumbColor: Color.create(0xA68BFF),
            showSteps: true,
            showTips: true,
        })
    }
}
