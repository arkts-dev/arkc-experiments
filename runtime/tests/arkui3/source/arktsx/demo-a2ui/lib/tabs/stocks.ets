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
    Text,
    Row,
    Button,
    Column,
    Card,
    Divider,
    TextVariant,
    A2UIJustify,
    A2UIAlign,
    ButtonVariant,
    List,
    ListDirection,
    Stocks,
    StocksOptions,
    Action,
    MockSurface,
    DynamicValueResolver,
} from "arktsx.a2ui"
import {
    AmbientTheme,
    Container,
    SizePolicy,
    Color,
    RoundedCorners,
    indents,
    Alignment,
} from "arktsx.ui"

const aapl = '{"name":"AAPL","color":"#00B4D8","values":[178,181.2,179.5,183.1,185.7,184.3,186.9,188.5,187.2,190.1,192.4,191,193.8,195.2,194.1,196.7,198.3,197,199.5,201.2]}'
const goog = '{"name":"GOOG","color":"#FF6B6B","values":[141.5,143.2,142,144.8,146.1,145.3,147.9,149.5,148.2,150.7,152.3,151,153.8,155.2,154,156.7,158.1,157,159.5,161.2]}'
const tsla = '{"name":"TSLA","color":"#4ECD60","values":[248.5,252.1,249.8,255.3,260.1,257.4,263.2,267.8,264.5,270.1,274.3,271,276.8,280.2,277.5,283.1,287.5,284.8,290.2,294.7]}'

const series: string[] = [aapl, goog, tsla]

@memo
export function TabStocks(): void {
    MockSurface() {
        Container({
            width: 420,
            heightPolicy: SizePolicy.Wrapped
        }) {
            List({
                direction: ListDirection.Vertical
            }) {
                StocksCard({
                    series: series,
                    title: "Stock Prices with grid, legend, dots",
                    chartType: "line", // default
                    showGrid: true,
                    showLegend: true,
                    showDots: true
                })
                StocksCard({
                    series: series,
                    title: "Stock Prices default (separate)",
                    separate: true
                })
                StocksCard({
                    series: series,
                    title: "Long long loooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong title",
                    showGrid: false,
                    showLegend: false,
                    showDots: false
                })
                StocksCard({
                    series: series,
                    title: "Long long loooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong title",
                    separate: true
                })
                StocksCard({
                    series: series,
                    title: "Stock Prices with grid, legend, dots",
                    description: "Long long loooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong description",
                    chartType: "line",
                    showGrid: true,
                    showLegend: true,
                    showDots: true
                })
                StocksCard({
                    series: series,
                    title: "Stock Prices default (separate)",
                    description: "Long long loooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong looooooooong description",
                    separate: true
                })
                StocksCard({
                    series: series,
                    title: "Stock Prices (area + grid)",
                    chartType: "area",
                    showGrid: true,
                    showLegend: false,
                    showDots: false
                })
                StocksCard({
                    series: series,
                    title: "Stock Prices (bar + legend)",
                    chartType: "bar",
                    showGrid: false,
                    showLegend: true,
                    showDots: false
                })
            }
        }
    }

}

@memo
function StocksCard(opt: StocksOptions) {
    Card({}) {
        Stocks(opt)
    }
}
