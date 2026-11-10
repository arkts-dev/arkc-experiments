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
    List,
    ListDirection,
    Action,
    MockSurface,
    DynamicValueResolver,
    A2UIWeather,
    WeatherOptions
} from "arktsx.a2ui"
import {
    AmbientTheme,
    Container,
    SizePolicy,
    Color,
    RoundedCorners,
    indents,
    Alignment,
    stroke,
    ImageByPathSVG,
    Size,
    size,
    Row
} from "arktsx.ui"
import {
    MutableState,
    rememberMutableState
} from "arkui.incremental.runtime"
import {
    FormFactorSettings
} from "./utils"

@memo
export function TabWeather(): void {
    const frameSize = rememberMutableState<Size>(
        size(420, 906)
    )
    FormFactorSettings(frameSize)
    MockSurface() {
        Container({
            width: frameSize.value.width,
            // height: frameSize.value.height,
            heightPolicy: SizePolicy.Wrapped
        }) {
            List({
                direction: ListDirection.Vertical
            }) {
                WeatherCard({
                    location: "Saint-Petersburg",
                    humidity: 72,
                    windSpeed: 15,
                    temperature: 13,
                    condition: "sunny",
                    pm25: 50,
                    windSpeedUnit: "km/h",
                    sunrise: 'Tue Apr 28 2026 07:04:00 GMT+0300 (Москва, стандартное время)',
                    sunset: 'Tue Apr 28 2026 11:47:00 GMT+0300 (Москва, стандартное время)',
                    forecastHours: [
                        "2026-04-28T05:00", "2026-04-28T06:00", "2026-04-28T07:00", "2026-04-28T08:00", "2026-04-28T09:00", "2026-04-28T10:00", "2026-04-28T11:00", "2026-04-28T12:00"
                    ],
                    forecastHoursTemps: [
                        "11", "12", "12", "13", "15", "15", "16", "17"
                    ],
                    forecastHoursConditions: [
                        "partly_cloudy", "cloudy", "rainy", "stormy", "snowy", "foggy", "windy", "clear_night"
                    ]
                })
                WeatherCard({
                    temperature: 14.1,
                    unit: "C",
                    condition: "foggy",
                    location: "Shanghai",
                    humidity: 91,
                    windSpeed: 8.4,
                    windSpeedUnit: "km/h",
                    forecastHours: [
                        "2026-04-28T05:00", "2026-04-28T06:00", "2026-04-28T07:00", "2026-04-28T08:00", "2026-04-28T09:00", "2026-04-28T10:00", "2026-04-28T11:00", "2026-04-28T12:00"
                    ],
                    forecastHoursTemps: [
                        "11", "12", "12", "13", "15", "15", "16", "17"
                    ],
                    forecastHoursConditions: [
                        "partly_cloudy", "cloudy", "rainy", "stormy", "snowy", "foggy", "windy", "clear_night"
                    ]
                })
                WeatherCard({
                    temperature: 14.1,
                    unit: "C",
                    condition: "rainy",
                    location: "People's Square, Huangpu District, Shanghai",
                    humidity: 91,
                    windSpeed: 8.4,
                    windSpeedUnit: "km/h",
                    forecastDays: ["2026-04-27", "2026-04-28", "2026-04-29", "2026-04-30", "2026-05-05"],
                    forecastDaysTemps: ["17°/14°", "14°/12°", "21°/10°", "22°/12°", "25°/12°"],
                    forecastDaysConditions: ["rainy", "rainy", "partly_cloudy", "partly_cloudy", "partly_cloudy"]
                })
                WeatherCard({
                    temperature: 14.1,
                    unit: "C",
                    condition: "snowy",
                    location: "Shanghai",
                    humidity: 91,
                    windSpeed: 8.4,
                    windSpeedUnit: "km/h",
                    forecastDays: ["2026-04-27", "2026-04-28", "2026-04-29", "2026-04-30", "2026-05-05"],
                    forecastDaysTemps: ["17°/14°", "14°/12°", "21°/10°", "22°/12°", "25°/12°"],
                    forecastDaysConditions: ["rainy", "rainy", "partly_cloudy", "partly_cloudy", "partly_cloudy"]
                })
                WeatherCard({
                    humidity: 72,
                    windSpeed: 15,
                    windSpeedUnit: "km/h",
                    condition: "stormy",
                    location: "Krung Thep Mahanakhon Amon Rattanakosin Mahinthara Ayuthaya Mahadilok Phop Noppharat Ratchathani Burirom Udomratchaniwet Mahasathan Amon Piman Awatan Sathit Sakkathattiya Witsanukam Prasit",
                    forecastDays: [
                        "2026-04-27", "2026-04-28", "2026-04-29", "2026-04-30", "2026-05-01", "2026-05-02", "2026-05-03", "2026-04-27", "2026-04-28", "2026-04-29", "2026-04-30", "2026-05-01", "2026-05-02", "2026-05-03"
                    ],
                    forecastDaysTemps: [
                        "11", "12", "12", "13", "15", "16", "17", "11", "12", "12", "13", "15", "16", "17"
                    ],
                    forecastDaysConditions: [
                        "sunny", "partly_cloudy", "cloudy", "rainy", "stormy", "snowy", "foggy", "windy", "clear_night", "sunny", "partly_cloudy", "cloudy", "rainy", "stormy"
                    ]
                })
                WeatherCard({
                    humidity: 72,
                    windSpeed: 15,
                    windSpeedUnit: "km/h",
                    condition: "cloudy",
                    temperature: 56.7,
                    forecastHours: [
                        // "5:00", "6:00", "7:00", "8:00", "9:00"
                        "2026-04-28T05:00", "2026-04-28T06:00", "2026-04-28T07:00", "2026-04-28T08:00", "2026-04-28T09:00",
                    ],
                    forecastHoursTemps: [
                        "11", "12", "12", "13", "15"
                    ],
                    forecastHoursConditions: [
                        "cloudy", "cloudy", "cloudy", "cloudy", "cloudy"
                    ]
                })
                WeatherCard({
                    condition: "clear_night",
                })
                WeatherCard({
                    condition: "windy",
                })
            }
        }
    }
}

@memo
function WeatherCard(opt: WeatherOptions) {
    A2UIWeather(opt)
}
