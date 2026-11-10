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

// Every presentation component on one board, so the derived role set can be
// looked at rather than reasoned about. No server and no LLM: the components
// take plain data, so the gallery renders stand-alone.
//
//   npm run compile:demo && GRASP_PROXY=1 npm run run:gallery
//
// Each section is labelled with the roles it exercises.

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    ApplicationContext,
    Column,
    Container,
    getGraspProxyEnv,
    HorizontalAlignment,
    indents,
    Row,
    RunApplication,
    SizePolicy,
    Text,
} from "arktsx.ui"
import { Process } from "arktsx.io"
import { Libc } from "arktsx.libc"
import { ChartSeries, currentSlideTheme } from "arktsx.preso"
import { ProvideBillboardTheme } from "../lib/billboardTheme"
import { BillboardBackground, BillboardBackgroundOptions } from "../lib/components/background"
import { BillboardCallout, BillboardCalloutOptions, BillboardPanel, BillboardPanelOptions } from "../lib/components/panels"
import {
    BillboardQuote,
    BillboardQuoteOptions,
    BillboardStepsFlow,
    BillboardStepsFlowOptions,
    StepSpec,
} from "../lib/components/flows"
import {
    BillboardKpiStat,
    BillboardKpiStatOptions,
    BillboardStatRow,
    BillboardStatRowOptions,
    DeltaTrend,
    StatSpec,
} from "../lib/components/stats"
import { BillboardDisplayText, BillboardDisplayTextOptions, BillboardKicker, BillboardKickerOptions } from "../lib/components/text"
import { BillboardChart, BillboardChartOptions } from "../lib/components/chart"

/** A labelled cell: the label says which roles the block below spends. */
@memo
function Cell(label: string, @memo content: () => void): void {
    const theme = currentSlideTheme()
    Column({
        contentGap: 10,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
    }) {
        Text(label, {
            fontSize: theme.captionSize,
            color: theme.textMuted,
            letterSpacing: 2,
            fontFamily: theme.fontFamily,
        })
        content()
    }
}

function steps(): StepSpec[] {
    const out: StepSpec[] = []
    out.push({ label: "Ingest", detail: "signals in" })
    out.push({ label: "Score", detail: "rank them" })
    out.push({ label: "Compose", detail: "lay them out" })
    out.push({ label: "Publish", detail: "to the board" })
    return out
}

function stats(): StatSpec[] {
    const out: StatSpec[] = []
    out.push({ value: "1.2M", label: "viewers", delta: "+18%", deltaTrend: DeltaTrend.Up })
    out.push({ value: "42", label: "sites", delta: "-3%", deltaTrend: DeltaTrend.Down })
    out.push({ value: "8.4%", label: "conversion", delta: "0.0", deltaTrend: DeltaTrend.Flat })
    out.push({ value: "312", label: "creatives", delta: "+9%", deltaTrend: DeltaTrend.Up })
    return out
}

@memo
function DemoChart(): void {
    const series: Array<ChartSeries> = []
    series.push({ name: "primary", values: [3.0, 5.0, 4.0, 8.0, 7.0, 11.0] })
    series.push({ name: "secondary", values: [2.0, 3.0, 6.0, 5.0, 9.0, 10.0] })
    series.push({ name: "tertiary", values: [1.0, 2.0, 2.0, 4.0, 3.0, 6.0] })
    const options = new BillboardChartOptions()
    options.type = "line"
    options.series = series
    BillboardChart(options)
}

@memo
function Masthead(): void {
    const kicker = new BillboardKickerOptions()
    kicker.text = "signal board"
    const title = new BillboardDisplayTextOptions()
    title.content = "One seed colour, forty-nine roles"
    title.role = "title"
    const subtitle = new BillboardDisplayTextOptions()
    subtitle.content = "Expressive model — secondary a third of the wheel round, tertiary two thirds"
    subtitle.role = "subtitle"
    Column({ contentGap: 8, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
        BillboardKicker(kicker)
        BillboardDisplayText(title)
        BillboardDisplayText(subtitle)
    }
}

/** Page 0 — the type scale, the stats and the chart: what a data slide spends. */
@memo
function DataPage(): void {
    const theme = currentSlideTheme()
    const hero = new BillboardKpiStatOptions()
    hero.value = "48"
    hero.label = "roles, derived from one colour"
    hero.delta = "+12"
    hero.deltaTrend = "up"
    hero.size = "large"
    hero.animate = false
    const row = new BillboardStatRowOptions()
    row.stats = stats()
    row.animate = false
    const flowOptions = new BillboardStepsFlowOptions()
    flowOptions.steps = steps()

    Column({
        contentGap: theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        contentHorizontalAlignment: HorizontalAlignment.Start,
        padding: indents(theme.gutter),
    }) {
        Masthead()
        Row({ contentGap: theme.gap * 2, widthPolicy: SizePolicy.Stretched, heightPolicy: SizePolicy.Wrapped }) {
            Cell("KPI — primary") { BillboardKpiStat(hero) }
            Cell("Stat row — up is positive, down is negative, flat is muted text") { BillboardStatRow(row) }
        }
        Cell("Steps — the accent family cycles per position") { BillboardStepsFlow(flowOptions) }
        Cell("Chart — series ramp: primary, secondary, tertiary, fixed, dim, outline") { DemoChart() }
    }
}

/** Page 1 — the surfaces: what a slide spends when it has to put something in a box. */
@memo
function SurfacePage(): void {
    const theme = currentSlideTheme()
    const panel = new BillboardPanelOptions()
    panel.title = "Panel — surface + outlineVariant hairline"
    const callout = new BillboardCalloutOptions()
    callout.title = "Callout — tertiaryContainer"
    callout.content = "An aside speaks in the third family: tertiaryContainer fill, tertiaryDim border, onTertiaryContainer ink."
    Column({
        contentGap: theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Start,
        padding: indents(theme.gutter),
    }) {
        Masthead()
        BillboardPanel(panel) {
            Text("A card is a surface-ladder step above the page, with an outlineVariant hairline. It is a neutral surface, so it belongs to the surface family rather than to a container.", {
                fontSize: theme.bodySize,
                color: theme.textPrimary,
                fontFamily: theme.fontFamily,
            })
        }
        BillboardCallout(callout)
    }
}

/** Page 2 — the pull-quote, which spends the third family on a full block. */
@memo
function QuotePage(): void {
    const theme = currentSlideTheme()
    const quote = new BillboardQuoteOptions()
    quote.quote = "The quote is a third voice — tertiary bar, tertiaryContainer mark."
    quote.attribution = "— the derived role set"
    Column({
        contentGap: theme.gap,
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Wrapped,
        contentHorizontalAlignment: HorizontalAlignment.Start,
        padding: indents(theme.gutter),
    }) {
        Masthead()
        BillboardQuote(quote)
    }
}

@memo
function GalleryApp(_context: ApplicationContext): void {
    ProvideBillboardTheme() {
        const backgroundOptions = new BillboardBackgroundOptions()
        backgroundOptions.background = "gradient"
        BillboardBackground(backgroundOptions) {
            const page = Process.current().getEnv("GALLERY_PAGE")
            if (page == "1") {
                SurfacePage()
            } else if (page == "2") {
                QuotePage()
            } else {
                DataPage()
            }
        }
    }
}

export function main(): void {
    Libc.initCrashHandlers()
    RunApplication((context: ApplicationContext): void => { GalleryApp(context) }, {
        appTitle: "Billboard Gallery",
        frameWidth: 1920,
        frameHeight: 1080,
        graspUrl: getGraspProxyEnv(),
        headless: Process.current().getEnv("HEADLESS") == "1",
        onDeinitApp: (app: ApplicationContext): void => {
            new StdProcess.ProcessManager().exit(0)
        },
    })
}
