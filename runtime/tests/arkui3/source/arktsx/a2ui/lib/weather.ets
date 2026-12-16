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
    UseStyle,
    OnBoundsChange,
    Text,
    TextStyle,
    Icon,
    Shapes,
    ThemeStyle,
    Styles,
    AmbientTheme,
    indents,
    SizePolicy,
    Column,
    Container,
    Row,
    ScrollableRow,
    OrientedFlowStyle,
    Alignment as FlowAlignment,
    Color,
    ComponentBoundsChangedEvent,
    CanvasCore,
    CustomDraw,
    FontLoader,
    pathPainter,
    LinearGradient,
    RadialGradient,
    Image,
    ImageStyle,
    ImageByPathSVG,
    ImageByPathPainter,
    media
} from "arktsx.ui"
import {
    Repeat,
    memoize,
    remember,
    rememberMutableState
} from "arkui.incremental.runtime"
import {
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicNumber,
    DynamicString,
    DynamicStringList
} from "./types"
import {
    currentDynamicValueResolver
} from "./state"

/** Resolved weather data for display */
interface WeatherDisplayData {
    temperature: number | undefined
    unit: string
    condition: string
    location: string
    humidity: number
    windSpeed: number
    windSpeedUnit: string
    forecastDays: Date[]
    forecastDaysTemps: string[]
    forecastDaysConditions: string[]
    forecastHours: Date[]
    forecastHoursTemps: string[]
    forecastHoursConditions: string[]
    // @SuppressWarnings("optional-interface-property")
    showHours?: boolean
    // @SuppressWarnings("optional-interface-property")
    sunrise?: Date
    // @SuppressWarnings("optional-interface-property")
    sunset?: Date
    // @SuppressWarnings("optional-interface-property")
    pm25?: number
}

// --- Options & Component ---

export class WeatherOptions extends CatalogComponentCommonOptions {
    temperature: DynamicNumber
    unit?: DynamicString
    condition: DynamicString
    location: DynamicString
    humidity?: DynamicNumber
    windSpeed?: DynamicNumber
    windSpeedUnit?: DynamicString
    forecastDays?: DynamicStringList
    forecastDaysTemps?: DynamicStringList
    forecastDaysConditions?: DynamicStringList
    width?: DynamicNumber
    height?: DynamicNumber
    backgroundColor?: DynamicString
    textColor?: DynamicString
    sunrise?: DynamicString
    sunset?: DynamicString
    pm25?: DynamicNumber
    forecastHours?: DynamicStringList
    forecastHoursTemps?: DynamicStringList
    forecastHoursConditions?: DynamicStringList

    constructor() {
        super()
        this.temperature = 0 as DynamicNumber
        this.condition = "sunny" as DynamicString
        this.location = "spb" as DynamicString
    }
    constructor(
        id: string = "",
        temperature: DynamicNumber = 0 as DynamicNumber,
        condition: DynamicString = "sunny" as DynamicString,
        location: DynamicString = "" as DynamicString
    ) {
        super(id)
        this.temperature = temperature
        this.condition = condition
        this.location = location
    }

    static fromJSON(jsonElement: jsonx.JsonElement): WeatherOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) return undefined

        const tempElem = jsonElement.tryGetElement("temperature")
        if (tempElem === undefined) return undefined
        const temperature = DynamicParser.parseDynamicNumber(tempElem)
        if (temperature === undefined) return undefined

        const condElem = jsonElement.tryGetElement("condition")
        if (condElem === undefined) return undefined
        const condition = DynamicParser.parseDynamicString(condElem)
        if (condition === undefined) return undefined

        const locElem = jsonElement.tryGetElement("location")
        if (locElem === undefined) return undefined
        const location = DynamicParser.parseDynamicString(locElem)
        if (location === undefined) return undefined

        const options = new WeatherOptions(commonOptions.id, temperature, condition, location)
        options.accessibility = commonOptions.accessibility
        options.weight = commonOptions.weight
        options.columnSpan = commonOptions.columnSpan
        options.rowSpan = commonOptions.rowSpan

        const unitElem = jsonElement.tryGetElement("unit")
        if (unitElem !== undefined) { const v = DynamicParser.parseDynamicString(unitElem); if (v !== undefined) options.unit = v }
        const humidElem = jsonElement.tryGetElement("humidity")
        if (humidElem !== undefined) { const v = DynamicParser.parseDynamicNumber(humidElem); if (v !== undefined) options.humidity = v }
        const windElem = jsonElement.tryGetElement("windSpeed")
        if (windElem !== undefined) { const v = DynamicParser.parseDynamicNumber(windElem); if (v !== undefined) options.windSpeed = v }
        const windUnitElem = jsonElement.tryGetElement("windSpeedUnit")
        if (windUnitElem !== undefined) { const v = DynamicParser.parseDynamicString(windUnitElem); if (v !== undefined) options.windSpeedUnit = v }
        const daysElem = jsonElement.tryGetElement("forecastDays")
        if (daysElem !== undefined) { const v = DynamicParser.parseDynamicStringList(daysElem); if (v !== undefined) options.forecastDays = v }
        const tempsElem = jsonElement.tryGetElement("forecastDaysTemps")
        if (tempsElem !== undefined) { const v = DynamicParser.parseDynamicStringList(tempsElem); if (v !== undefined) options.forecastDaysTemps = v }
        const hoursElem = jsonElement.tryGetElement("forecastHours")
        if (hoursElem !== undefined) { const v = DynamicParser.parseDynamicStringList(hoursElem); if (v !== undefined) options.forecastHours = v }
        const hoursTempsElem = jsonElement.tryGetElement("forecastHoursTemps")
        if (hoursTempsElem !== undefined) { const v = DynamicParser.parseDynamicStringList(hoursTempsElem); if (v !== undefined) options.forecastHoursTemps = v }
        const fcondElem = jsonElement.tryGetElement("forecastDaysConditions")
        if (fcondElem !== undefined) { const v = DynamicParser.parseDynamicStringList(fcondElem); if (v !== undefined) options.forecastDaysConditions = v }
        const fcondHoursElem = jsonElement.tryGetElement("forecastHoursConditions")
        if (fcondHoursElem !== undefined) { const v = DynamicParser.parseDynamicStringList(fcondHoursElem); if (v !== undefined) options.forecastHoursConditions = v }
        const widthElem = jsonElement.tryGetElement("width")
        if (widthElem !== undefined) { const v = DynamicParser.parseDynamicNumber(widthElem); if (v !== undefined) options.width = v }
        const heightElem = jsonElement.tryGetElement("height")
        if (heightElem !== undefined) { const v = DynamicParser.parseDynamicNumber(heightElem); if (v !== undefined) options.height = v }
        const bgColorElem = jsonElement.tryGetElement("backgroundColor")
        if (bgColorElem !== undefined) { const v = DynamicParser.parseDynamicString(bgColorElem); if (v !== undefined) options.backgroundColor = v }
        const textColorElem = jsonElement.tryGetElement("textColor")
        if (textColorElem !== undefined) { const v = DynamicParser.parseDynamicString(textColorElem); if (v !== undefined) options.textColor = v }
        const sunriseElem = jsonElement.tryGetElement("sunrise")
        if (sunriseElem !== undefined) { const v = DynamicParser.parseDynamicString(sunriseElem); if (v !== undefined) options.sunrise = v }
        const sunsetElem = jsonElement.tryGetElement("sunset")
        if (sunsetElem !== undefined) { const v = DynamicParser.parseDynamicString(sunsetElem); if (v !== undefined) options.sunset = v }
        const pm25Elem = jsonElement.tryGetElement("pm25")
        if (pm25Elem !== undefined) { const v = DynamicParser.parseDynamicNumber(pm25Elem); if (v !== undefined) options.pm25 = v }

        return options
    }
}

@memo
export function A2UIWeather(options: WeatherOptions): void {
    const resolver = currentDynamicValueResolver()
    const height = options.height !== undefined
        ? (resolver.resolveDynamicNumber(options.height!) ?? 220)
        : 220

    const temperature = resolver.resolveDynamicNumber(options.temperature) ?? 0
    const condition = resolver.resolveDynamicString(options.condition) ?? "sunny"
    const location = resolver.resolveDynamicString(options.location) ?? ""
    const unit = options.unit !== undefined ? (resolver.resolveDynamicString(options.unit!) ?? "C") : "C"
    const humidity = options.humidity !== undefined ? (resolver.resolveDynamicNumber(options.humidity!) ?? 0.0) : 0.0
    const windSpeed = options.windSpeed !== undefined ? (resolver.resolveDynamicNumber(options.windSpeed!) ?? 0.0) : 0.0
    const windSpeedUnit = options.windSpeedUnit !== undefined ? (resolver.resolveDynamicString(options.windSpeedUnit!) ?? "km/h") : "km/h"
    const forecastDays: string[] = options.forecastDays !== undefined ? (resolver.resolveDynamicStringList(options.forecastDays!) ?? [] as string[]) : [] as string[]
    const forecastDaysTemps: string[] = options.forecastDaysTemps !== undefined ? (resolver.resolveDynamicStringList(options.forecastDaysTemps!) ?? [] as string[]) : [] as string[]
    const forecastDaysConditions: string[] = options.forecastDaysConditions !== undefined ? (resolver.resolveDynamicStringList(options.forecastDaysConditions!) ?? [] as string[]) : [] as string[]
    const forecastHours: string[] = options.forecastHours !== undefined ? (resolver.resolveDynamicStringList(options.forecastHours!) ?? [] as string[]) : [] as string[]
    const forecastHoursTemps: string[] = options.forecastHoursTemps !== undefined ? (resolver.resolveDynamicStringList(options.forecastHoursTemps!) ?? [] as string[]) : [] as string[]
    const forecastHoursConditions: string[] = options.forecastHoursConditions !== undefined
        ? (resolver.resolveDynamicStringList(options.forecastHoursConditions!) ?? [] as string[]) : [] as string[]
    const sunrise = options.sunrise !== undefined ? resolver.resolveDynamicString(options.sunrise!) : undefined
    const sunset = options.sunset !== undefined ? resolver.resolveDynamicString(options.sunset!) : undefined
    const pm25 = options.pm25 !== undefined ? resolver.resolveDynamicNumber(options.pm25!) : undefined

    const showHours = (forecastHours.length > 0) && (forecastHoursTemps.length > 0)

    WeatherWidget(
        // @SuppressWarnings("union-call")
        height.toString(),
        createWeatherData(
            temperature,
            unit,
            condition,
            location,
            humidity,
            windSpeed,
            windSpeedUnit,
            forecastDays,
            forecastDaysTemps,
            forecastDaysConditions,
            forecastHours,
            forecastHoursTemps,
            forecastHoursConditions,
            showHours,
            sunrise,
            sunset,
            pm25
        )
    )
}

@memo
function createWeatherData(
    temperature: number,
    unit: string,
    condition: string,
    location: string,
    humidity: number,
    windSpeed: number,
    windSpeedUnit: string,
    forecastDays: string[],
    forecastDaysTemps: string[],
    forecastDaysConditions: string[],
    forecastHours: string[],
    forecastHoursTemps: string[],
    forecastHoursConditions: string[],
    showHours?: boolean,
    sunrise?: string,
    sunset?: string,
    pm25?: number,
): WeatherDisplayData {
    let count: int = Math.min(
        forecastHours.length,
        forecastHoursTemps.length,
        forecastHoursConditions.length
    ).toInt()

    const createDate: (d: string) => Date = (d: string) => {
        try {
            return new Date(d)
        } catch (error) {
            console.log('[createDate] Error creating Date', d)
        }
        return new Date(0)
    }
    const forecastDaysArray: Date[] = forecastDays.map((it: string) => { return createDate(it) })
    let forecastHoursArray: Date[] = forecastHours.map((it: string) => { return createDate(it) })
    // @memo params: copy to plain locals so truthiness guards narrow without `!`.
    const sunriseStr = sunrise
    const sunsetStr = sunset
    const sunriseDate = sunriseStr !== undefined && sunriseStr.length > 0 ? createDate(sunriseStr) : undefined
    const sunsetDate = sunsetStr !== undefined && sunsetStr.length > 0 ? createDate(sunsetStr) : undefined
    let forecastHoursTempsArray: string[] = forecastHoursTemps
    let forecastHoursConditionsArray: string[] = forecastHoursConditions

    if (count > 0 && sunriseDate !== undefined) {
        const sunriseTime: Date = sunriseDate
        for (let idx: int = 0; idx < count; idx++) {
            if (forecastHoursArray[idx].getTime() > sunriseTime.getTime()) {
                if (idx > 0) {
                    forecastHoursArray = forecastHoursArray.slice(0, idx).concat([sunriseTime]).concat(forecastHoursArray.slice(idx))
                    forecastHoursTempsArray = forecastHoursTempsArray.slice(0, idx).concat([forecastHoursTempsArray[idx]]).concat(forecastHoursTempsArray.slice(idx))
                    forecastHoursConditionsArray = forecastHoursConditionsArray.slice(0, idx).concat(["sunrise"]).concat(forecastHoursConditionsArray.slice(idx))
                    count++
                }
                break
            }
        }
    }
    if (count > 0 && sunsetDate !== undefined) {
        const sunsetTime: Date = sunsetDate
        for (let idx = 0; idx < count; idx++) {
            if (forecastHoursArray[idx].getTime() > sunsetTime.getTime()) {
                if (idx > 0) {
                    forecastHoursArray = forecastHoursArray.slice(0, idx).concat([sunsetTime]).concat(forecastHoursArray.slice(idx))
                    forecastHoursTempsArray = forecastHoursTempsArray.slice(0, idx).concat([forecastHoursTempsArray[idx]]).concat(forecastHoursTempsArray.slice(idx))
                    forecastHoursConditionsArray = forecastHoursConditionsArray.slice(0, idx).concat(["sunset"]).concat(forecastHoursConditionsArray.slice(idx))
                }
                break
            }
        }
    }
    return {
        temperature: temperature,
        unit: unit,
        condition: condition,
        location: location,
        humidity: humidity,
        windSpeed: windSpeed,
        windSpeedUnit: windSpeedUnit,
        forecastDays: forecastDaysArray,
        forecastDaysTemps: forecastDaysTemps,
        forecastDaysConditions: forecastDaysConditions,
        forecastHours: forecastHoursArray,
        forecastHoursTemps: forecastHoursTempsArray,
        forecastHoursConditions: forecastHoursConditionsArray,
        sunrise: sunriseDate,
        sunset: sunsetDate,
        pm25: pm25,
        showHours: showHours
    } as WeatherDisplayData
}

@memo
function WeatherWidget(
    heightSpec: string,
    data: WeatherDisplayData
) {
    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Fixed,
        heightSpec: heightSpec,
        hoverable: false,
        clippable: true,
        contentGapStretched: true
    } as OrientedFlowStyle) {
        UseStyle(ThemeStyle("Weather"))
        const conditionStyle = Styles.substyle(ThemeStyle("Weather"), data.condition)
        if (conditionStyle !== undefined) {
            UseStyle(conditionStyle)
        }

        const forecastTimes: Date[] = data.showHours === true ? data.forecastHours : data.forecastDays
        const forecastTemperature: string[] = data.showHours === true ? data.forecastHoursTemps : data.forecastDaysTemps
        const forecastConditions: string[] = data.showHours === true ? data.forecastHoursConditions : data.forecastDaysConditions

        const count: int = Math.min(forecastTimes.length, forecastTemperature.length, forecastConditions.length).toInt()
        const temperatureArray: number[] = forecastTemperature.map((it: string) => { return parseInt(it) })
        const tempInfo: string = (temperatureArray.length === 0) ? "" : `${formatTemp(Math.max(...temperatureArray), data.unit)}/${formatTemp(Math.min(...temperatureArray), data.unit)}`

        Column({
            contentGapStretched: true
        }) {
            Row({
                contentGapStretched: true,
                heightPolicy: SizePolicy.Wrapped
            }) {
                Text(
                    formatLocation(data.location),
                    ThemeStyle("Weather", "Location") as TextStyle
                )
                ConditionIcon(
                    data.condition,
                    {
                        alignment: FlowAlignment.RightTop,
                        width: 40,
                        height: 40,
                    }
                )
            }
            Row({
                contentGapStretched: true
            }) {
                Text(
                    data.temperature !== undefined ? `${formatTemp(data.temperature!, data.unit)}` : "--",
                    ThemeStyle("Weather", "Temperature") as TextStyle
                )
                Column({
                    contentGap: AmbientTheme().spacing.sm,
                    contentAlignment: FlowAlignment.RightCenter
                } as OrientedFlowStyle) {
                    Text(
                        formatPM25(data.pm25),
                        ThemeStyle("Weather", "Info") as TextStyle
                    ) {
                        UseStyle({
                            alignment: FlowAlignment.RightTop
                        })
                    }
                    Text(
                        `${tempInfo}`,
                        ThemeStyle("Weather", "Info") as TextStyle
                    ) {
                        UseStyle({
                            alignment: FlowAlignment.RightTop
                        })
                    }
                }
            }
        }
        // Forecast strip
        ScrollableRow({}) {
            Repeat(count, (idx: int) => {
                forecastItem(
                    forecastTimes[idx],
                    forecastConditions[idx],
                    temperatureArray[idx],
                    data.unit,
                    data.showHours
                )
            })
        }
    }
}

@memo
function forecastItem(
    forecastTime: Date,
    forecastCondition: string,
    forecastTemperature: number,
    temperatureUnit: string,
    showHours?: boolean
) {
    Column({
        widthSpec: '20%',
        contentAlignment: FlowAlignment.Center,
        contentGapStretched: true
    }) {
        Column({
            contentAlignment: FlowAlignment.Center,
        }) {
            if (showHours === true) {
                Text(
                    formatTimeFrame(forecastTime),
                    ThemeStyle("Weather", "TimeTitle") as TextStyle
                )
            }
            Text(
                `${showHours === true ? formatTime(forecastTime) : formatDate(forecastTime)}`,
                ThemeStyle("Weather", "TimeTitle") as TextStyle
            )

            Column({
                heightPolicy: SizePolicy.Wrapped,
                contentGap: AmbientTheme().spacing.sm,
            }) {
                ConditionIcon(
                    forecastCondition,
                    {
                        alignment: FlowAlignment.Center,
                        width: 30,
                        height: 30,
                    }
                )
                if (forecastCondition != "sunrise" && forecastCondition != "sunset") {
                    Text(
                        `${formatTemp(forecastTemperature, temperatureUnit)}`,
                        ThemeStyle("Weather", "TimeTemperature") as TextStyle
                    )
                } else {
                    Text(
                        `${forecastCondition}`,
                        ThemeStyle("Weather", "TimeTemperature") as TextStyle
                    )
                }
            }
        }
    }
}

@memo
function Sunny(imageStyle?: ImageStyle) {
    const icon_sun = "M32 54C33.1046 54 34 54.8954 34 56V62C34 63.1046 33.1046 64 32 64C30.8954 64 30 63.1046 30 62V56C30 54.8954 30.8954 54 32 54ZM13.6133 47.5566C14.3943 46.7756 15.6613 46.7756 16.4424 47.5566C17.2231 48.3376 17.2231 49.6038 16.4424 50.3848L12.1992 54.6279C11.4182 55.4086 10.1521 55.4086 9.37109 54.6279C8.59005 53.8469 8.59005 52.5799 9.37109 51.7988L13.6133 47.5566ZM47.5547 47.5566C48.3357 46.7756 49.6018 46.7756 50.3828 47.5566L54.626 51.7988C55.4069 52.5798 55.4068 53.8459 54.626 54.627C53.8449 55.408 52.5789 55.408 51.7979 54.627L47.5547 50.3848C46.7738 49.6038 46.7739 48.3377 47.5547 47.5566ZM32 14C41.9411 14 50 22.0589 50 32C50 41.9411 41.9411 50 32 50C22.0589 50 14 41.9411 14 32C14 22.0589 22.0589 14 32 14ZM8 30C9.10457 30 10 30.8954 10 32C10 33.1046 9.10457 34 8 34H2C0.895431 34 4.82823e-08 33.1046 0 32C8.05688e-08 30.8954 0.895431 30 2 30H8ZM62 30C63.1046 30 64 30.8954 64 32C64 33.1046 63.1046 34 62 34H56C54.8954 34 54 33.1046 54 32C54 30.8954 54.8954 30 56 30H62ZM9.37109 9.37305C10.1521 8.59201 11.4182 8.59203 12.1992 9.37305L16.4424 13.6152C17.2234 14.3962 17.2232 15.6623 16.4424 16.4434C15.6613 17.2244 14.3953 17.2244 13.6143 16.4434L9.37109 12.2012C8.59017 11.4202 8.59033 10.1541 9.37109 9.37305ZM51.7969 9.37305C52.5779 8.592 53.8449 8.592 54.626 9.37305C55.4066 10.1541 55.4068 11.4202 54.626 12.2012L50.3828 16.4434C49.6018 17.2244 48.3357 17.2244 47.5547 16.4434C46.7737 15.6623 46.7737 14.3963 47.5547 13.6152L51.7969 9.37305ZM32 0C33.1046 0 34 0.895431 34 2V8C34 9.10457 33.1046 10 32 10C30.8954 10 30 9.10457 30 8V2C30 0.895431 30.8954 0 32 0Z"
    Container({ color: Color.Transparent }) {
        UseStyle(imageStyle)
        ImageByPathSVG(icon_sun, {
            width: 70,
            height: 70,
            overlay: true,
            foreground: Color.create(0xF7CE00)
        }) {
            UseStyle(imageStyle)
        }
    }
}

@memo
function PartlyCloudy(imageStyle?: ImageStyle) {
    const icon_partly_cloudy = "M20 24C28.3686 24 35.5355 29.1404 38.5186 36.4355C39.6316 36.1507 40.7982 36 42 36C49.732 36 56 42.268 56 50C56 57.732 49.732 64 42 64H20C8.95431 64 0 55.0457 0 44C0 32.9543 8.95431 24 20 24ZM63.998 64H63.9883V63.9902H63.998V64ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    const icon_partly_cloudy_sun = "M63.998 64H63.9883V63.9902H63.998V64ZM35 12C44.3888 12 52 19.6112 52 29C52 38.3888 44.3888 46 35 46C25.6112 46 18 38.3888 18 29C18 19.6112 25.6112 12 35 12ZM62 27C63.1046 27 64 27.8954 64 29C64 30.1046 63.1046 31 62 31H58C56.8954 31 56 30.1046 56 29C56 27.8954 56.8954 27 58 27H62ZM14.4922 8.49414C15.2732 7.71314 16.5393 7.71324 17.3203 8.49414L20.1494 11.3223C20.9303 12.1032 20.9301 13.3693 20.1494 14.1504C19.3684 14.9314 18.1014 14.9314 17.3203 14.1504L14.4922 11.3223C13.7113 10.5413 13.7113 9.27515 14.4922 8.49414ZM52.6797 8.49414C53.4607 7.71309 54.7268 7.71309 55.5078 8.49414C56.2888 9.2752 56.2888 10.5412 55.5078 11.3223L52.6797 14.1504C51.8987 14.9314 50.6326 14.9313 49.8516 14.1504C49.0705 13.3693 49.0705 12.1033 49.8516 11.3223L52.6797 8.49414ZM35 0C36.1046 0 37 0.895431 37 2V6C37 7.10457 36.1046 8 35 8C33.8954 8 33 7.10457 33 6V2C33 0.895431 33.8954 0 35 0ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    Container({ color: Color.Transparent }) {
        UseStyle(imageStyle)
        ImageByPathSVG(icon_partly_cloudy_sun, {
            overlay: true,
            foreground: Color.create(0xF7CE00)
        }) {
            UseStyle(imageStyle)
        }
        UseStyle(imageStyle)
        ImageByPathSVG(icon_partly_cloudy, {
            overlay: true,
            foreground: Color.create(0xFFFFFF)
        }) {
            UseStyle(imageStyle)
        }
    }
}

@memo
function Cloudy(imageStyle?: ImageStyle) {
    const icon_cloudy = "M24 24C32.3686 24 39.5355 29.1404 42.5186 36.4355C43.6316 36.1507 44.7982 36 46 36C53.732 36 60 42.268 60 50C60 57.732 53.732 64 46 64H24C12.9543 64 4 55.0457 4 44C4 32.9543 12.9543 24 24 24ZM63.998 64H63.9883V63.9902H63.998V64ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    Container({ color: Color.Transparent }) {
        UseStyle(imageStyle)
        ImageByPathSVG(icon_cloudy, {
            overlay: true,
            foreground: Color.create(0xFFFFFF)
        }) {
            UseStyle(imageStyle)
        }
    }
}

@memo
function Rainy(imageStyle?: ImageStyle) {
    const icon_rainy = "M63.998 64H63.9883V63.9902H63.998V64ZM17.5527 51.0146C17.8387 49.9479 18.9352 49.3149 20.002 49.6006C21.0688 49.8865 21.7018 50.9829 21.416 52.0498L20.3809 55.9141C20.0949 56.9808 18.9985 57.614 17.9316 57.3281C16.8648 57.0423 16.2319 55.9458 16.5176 54.8789L17.5527 51.0146ZM28.5527 51.0146C28.8387 49.9479 29.9352 49.3149 31.002 49.6006C32.0688 49.8865 32.7018 50.9829 32.416 52.0498L31.3809 55.9141C31.0949 56.9808 29.9985 57.614 28.9316 57.3281C27.8648 57.0423 27.2319 55.9458 27.5176 54.8789L28.5527 51.0146ZM39.5527 51.0146C39.8387 49.9479 40.9352 49.3149 42.002 49.6006C43.0688 49.8865 43.7018 50.9829 43.416 52.0498L42.3809 55.9141C42.0949 56.9808 40.9985 57.614 39.9316 57.3281C38.8648 57.0423 38.2319 55.9458 38.5176 54.8789L39.5527 51.0146ZM24 6C32.3686 6 39.5355 11.1404 42.5186 18.4355C43.6316 18.1507 44.7982 18 46 18C53.732 18 60 24.268 60 32C60 39.732 53.732 46 46 46H24C12.9543 46 4 37.0457 4 26C4 14.9543 12.9543 6 24 6ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    Container({ color: Color.Transparent }) {
        UseStyle(imageStyle)
        ImageByPathSVG(icon_rainy, {
            overlay: true,
            foreground: Color.create(0xFFFFFF)
        }) {
            UseStyle(imageStyle)
        }
    }
}

@memo
function Stormy(imageStyle?: ImageStyle) {
    const icon_stormy_cloud = "M63.998 64H63.9883V63.9902H63.998V64ZM24 2C32.3686 2 39.5355 7.1404 42.5186 14.4355C43.6316 14.1507 44.7982 14 46 14C53.732 14 60 20.268 60 28C60 35.732 53.732 42 46 42H24C12.9543 42 4 33.0457 4 22C4 10.9543 12.9543 2 24 2ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    const icon_stormy_lightning = "M63.998 64H63.9883V63.9902H63.998V64ZM32 44H44L21 62L28 48H16L38 30L32 44ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    Container({ color: Color.Transparent }) {
        UseStyle(imageStyle)
        ImageByPathSVG(icon_stormy_cloud, {
            overlay: true,
            foreground: Color.create(0xFFFFFF)
        }) {
            UseStyle(imageStyle)
        }
        UseStyle(imageStyle)
        ImageByPathSVG(icon_stormy_lightning, {
            overlay: true,
            foreground: Color.create(0xF7CE00)
        }) {
            UseStyle(imageStyle)
        }
    }
}

@memo
function Snowy(imageStyle?: ImageStyle) {
    const icon_snowy = "M63.998 64H63.9883V63.9902H63.998V64ZM23 48C23.5523 48 24 48.4477 24 49V51.5342L25.7773 49.7578C26.1679 49.3673 26.8009 49.3673 27.1914 49.7578C27.5818 50.1484 27.5819 50.7814 27.1914 51.1719L25.3623 53H28C28.5523 53 29 53.4477 29 54C29 54.5523 28.5523 55 28 55H25.3623L27.1914 56.8281C27.5819 57.2186 27.5819 57.8526 27.1914 58.2432C26.801 58.6334 26.1678 58.6333 25.7773 58.2432L24 56.4658V59C24 59.5523 23.5523 60 23 60C22.4477 60 22 59.5523 22 59V56.3633L20.1201 58.2432C19.7296 58.6332 19.0965 58.6334 18.7061 58.2432C18.3155 57.8526 18.3155 57.2186 18.7061 56.8281L20.5342 55H18C17.4477 55 17 54.5523 17 54C17 53.4477 17.4477 53 18 53H20.5342L18.7061 51.1719C18.3156 50.7814 18.3157 50.1484 18.7061 49.7578C19.0966 49.3673 19.7296 49.3673 20.1201 49.7578L22 51.6367V49C22 48.4477 22.4477 48 23 48ZM41 49C41.5523 49 42 49.4477 42 50V51.6719L43.3789 50.293C43.7694 49.9025 44.4025 49.9025 44.793 50.293C45.1834 50.6835 45.1834 51.3165 44.793 51.707L43.499 53H45C45.5523 53 46 53.4477 46 54C46 54.5523 45.5523 55 45 55H43.4111L44.5508 56.1387C44.9413 56.5292 44.9413 57.1632 44.5508 57.5537C44.1603 57.944 43.5272 57.9439 43.1367 57.5537L42 56.417V58C42 58.5523 41.5523 59 41 59C40.4477 59 40 58.5523 40 58V56.5L39.1357 57.3643C38.7452 57.7545 38.1121 57.7546 37.7217 57.3643C37.3313 56.9738 37.3315 56.3407 37.7217 55.9502L38.6719 55H37C36.4477 55 36 54.5523 36 54C36 53.4477 36.4477 53 37 53H38.583L37.4795 51.8965C37.0891 51.506 37.0892 50.8729 37.4795 50.4824C37.87 50.0919 38.503 50.092 38.8936 50.4824L40 51.5879V50C40 49.4477 40.4477 49 41 49ZM24 6C32.3686 6 39.5355 11.1404 42.5186 18.4355C43.6316 18.1507 44.7982 18 46 18C53.732 18 60 24.268 60 32C60 39.732 53.732 46 46 46H24C12.9543 46 4 37.0457 4 26C4 14.9543 12.9543 6 24 6ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    Container({ color: Color.Transparent }) {
        UseStyle(imageStyle)
        ImageByPathSVG(icon_snowy, {
            overlay: true,
            foreground: Color.create(0xFFFFFF)
        }) {
            UseStyle(imageStyle)
        }
    }
}

@memo
function Foggy(imageStyle?: ImageStyle) {
    const icon_foggy = "M63.998 64H63.9883V63.9902H63.998V64ZM15 47C16.6569 47 18 48.3431 18 50C18 51.6569 16.6569 53 15 53H3C1.34315 53 9.50985e-08 51.6569 0 50C7.24234e-08 48.3431 1.34315 47 3 47H15ZM38 47C39.6569 47 41 48.3431 41 50C41 51.6569 39.6569 53 38 53H26C24.3431 53 23 51.6569 23 50C23 48.3431 24.3431 47 26 47H38ZM61 47C62.6569 47 64 48.3431 64 50C64 51.6569 62.6569 53 61 53H49C47.3431 53 46 51.6569 46 50C46 48.3431 47.3431 47 49 47H61ZM15.5 34C16.8807 34 18 35.1193 18 36.5C18 37.8807 16.8807 39 15.5 39H4.5C3.11929 39 2 37.8807 2 36.5C2 35.1193 3.11929 34 4.5 34H15.5ZM37.5 34C38.8807 34 40 35.1193 40 36.5C40 37.8807 38.8807 39 37.5 39H26.5C25.1193 39 24 37.8807 24 36.5C24 35.1193 25.1193 34 26.5 34H37.5ZM59.5 34C60.8807 34 62 35.1193 62 36.5C62 37.8807 60.8807 39 59.5 39H48.5C47.1193 39 46 37.8807 46 36.5C46 35.1193 47.1193 34 48.5 34H59.5ZM16 22C17.1046 22 18 22.8954 18 24C18 25.1046 17.1046 26 16 26H6C4.89543 26 4 25.1046 4 24C4 22.8954 4.89543 22 6 22H16ZM37 22C38.1046 22 39 22.8954 39 24C39 25.1046 38.1046 26 37 26H27C25.8954 26 25 25.1046 25 24C25 22.8954 25.8954 22 27 22H37ZM58 22C59.1046 22 60 22.8954 60 24C60 25.1046 59.1046 26 58 26H48C46.8954 26 46 25.1046 46 24C46 22.8954 46.8954 22 48 22H58ZM16.5 11C17.3284 11 18 11.6716 18 12.5C18 13.3284 17.3284 14 16.5 14H7.5C6.67157 14 6 13.3284 6 12.5C6 11.6716 6.67157 11 7.5 11H16.5ZM36.5 11C37.3284 11 38 11.6716 38 12.5C38 13.3284 37.3284 14 36.5 14H27.5C26.6716 14 26 13.3284 26 12.5C26 11.6716 26.6716 11 27.5 11H36.5ZM56.5 11C57.3284 11 58 11.6716 58 12.5C58 13.3284 57.3284 14 56.5 14H47.5C46.6716 14 46 13.3284 46 12.5C46 11.6716 46.6716 11 47.5 11H56.5ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    Container({ color: Color.Transparent }) {
        UseStyle(imageStyle)
        ImageByPathSVG(icon_foggy, {
            overlay: true,
            foreground: Color.create(0xFFFFFF)
        }) {
            UseStyle(imageStyle)
        }
    }
}

@memo
function Windy(imageStyle?: ImageStyle) {
    const icon_windy = "M63.998 64H63.9883V63.9902H63.998V64ZM41 39C46.5228 39 51 43.4772 51 49C51 54.5228 46.5228 59 41 59C35.4772 59 31 54.5228 31 49C31 47.3431 32.3431 46 34 46C35.6569 46 37 47.3431 37 49C37 51.2091 38.7909 53 41 53C43.2091 53 45 51.2091 45 49C45 46.7909 43.2091 45 41 45H5C3.34315 45 2 43.6569 2 42C2 40.3431 3.34315 39 5 39H41ZM49 9C56.1797 9 62 14.8203 62 22C62 29.1797 56.1797 35 49 35H5C3.34315 35 2 33.6569 2 32C2 30.3431 3.34315 29 5 29H49C52.866 29 56 25.866 56 22C56 18.134 52.866 15 49 15C45.134 15 42 18.134 42 22C42 23.6569 40.6569 25 39 25C37.3431 25 36 23.6569 36 22C36 14.8203 41.8203 9 49 9ZM24 5C29.5228 5 34 9.47715 34 15C34 20.5228 29.5228 25 24 25H5C3.34315 25 2 23.6569 2 22C2 20.3431 3.34315 19 5 19H24C26.2091 19 28 17.2091 28 15C28 12.7909 26.2091 11 24 11C21.7909 11 20 12.7909 20 15C20 16.6569 18.6569 18 17 18C15.3431 18 14 16.6569 14 15C14 9.47715 18.4772 5 24 5ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    Container({ color: Color.Transparent }) {
        UseStyle(imageStyle)
        ImageByPathSVG(icon_windy, {
            overlay: true,
            foreground: Color.create(0xFFFFFF)
        }) {
            UseStyle(imageStyle)
        }
    }
}

@memo
function ClearNight(imageStyle?: ImageStyle) {
    const icon_clear_night = "M63.998 64H63.9883V63.9902H63.998V64ZM23.1572 9C21.7911 12.0207 21.0313 15.3745 21.0312 18.9053C21.0312 32.1947 31.805 42.9686 45.0947 42.9688C48.6256 42.9688 51.9792 42.2079 55 40.8418C51.2243 49.1907 42.8224 54.9999 33.0635 55C19.7738 55 9.00018 44.2269 9 30.9375C9 21.179 14.8085 12.7758 23.1572 9ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    Container({ color: Color.Transparent }) {
        UseStyle(imageStyle)
        ImageByPathSVG(icon_clear_night, {
            overlay: true,
            foreground: Color.create(0xF7CE00)
        }) {
            UseStyle(imageStyle)
        }
    }
}

@memo
function Sunrise(imageStyle?: ImageStyle) {
    const icon_sunrise = "M63.998 64H63.9883V63.9902H63.998V64ZM8 32C9.10457 32 10 32.8954 10 34C10 35.1046 9.10457 36 8 36H2C0.895431 36 4.82823e-08 35.1046 0 34C8.05688e-08 32.8954 0.895431 32 2 32H8ZM32 18C41.9411 18 50 26.0589 50 36H14C14 26.0589 22.0589 18 32 18ZM62 32C63.1046 32 64 32.8954 64 34C64 35.1046 63.1046 36 62 36H56C54.8954 36 54 35.1046 54 34C54 32.8954 54.8954 32 56 32H62ZM9.37109 13.373C10.1521 12.592 11.4182 12.5921 12.1992 13.373L16.4424 17.6152C17.2234 18.3963 17.2234 19.6633 16.4424 20.4443C15.6614 21.2251 14.3953 21.225 13.6143 20.4443L9.37109 16.2012C8.59025 15.4202 8.59025 14.1541 9.37109 13.373ZM51.7969 13.3721C52.5779 12.591 53.8449 12.591 54.626 13.3721C55.4067 14.153 55.4066 15.4192 54.626 16.2002L50.3828 20.4434C49.6018 21.2242 48.3357 21.2242 47.5547 20.4434C46.7737 19.6624 46.7738 18.3963 47.5547 17.6152L51.7969 13.3721ZM32 4C33.1046 4 34 4.89543 34 6V12C34 13.1046 33.1046 14 32 14C30.8954 14 30 13.1046 30 12V6C30 4.89543 30.8954 4 32 4ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    const icon_sunrise_up_arrow = "M63.998 64H63.9883V63.9902H63.998V64ZM30.4561 46.4277C31.4061 45.8577 32.5939 45.8578 33.5439 46.4277L43.5439 52.4277C44.9643 53.2803 45.4246 55.1233 44.5723 56.5439C43.7196 57.9641 41.8765 58.4246 40.4561 57.5723L32 52.499L23.5439 57.5723C22.1234 58.4243 20.2802 57.9642 19.4277 56.5439C18.5754 55.1235 19.0359 53.2804 20.4561 52.4277L30.4561 46.4277ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    Container({ color: Color.Transparent }) {
        UseStyle(imageStyle)
        ImageByPathSVG(icon_sunrise, {
            overlay: true,
            foreground: Color.create(0xF7CE00)
        }) {
            UseStyle(imageStyle)
        }
        UseStyle(imageStyle)
        ImageByPathSVG(icon_sunrise_up_arrow, {
            overlay: true,
            foreground: Color.create(0xFFFFFF)
        }) {
            UseStyle(imageStyle)
        }
    }
}

@memo
function Sunset(imageStyle?: ImageStyle) {
    const icon_sunset = "M63.998 64H63.9883V63.9902H63.998V64ZM8 32C9.10457 32 10 32.8954 10 34C10 35.1046 9.10457 36 8 36H2C0.895431 36 4.82823e-08 35.1046 0 34C8.05688e-08 32.8954 0.895431 32 2 32H8ZM32 18C41.9411 18 50 26.0589 50 36H14C14 26.0589 22.0589 18 32 18ZM62 32C63.1046 32 64 32.8954 64 34C64 35.1046 63.1046 36 62 36H56C54.8954 36 54 35.1046 54 34C54 32.8954 54.8954 32 56 32H62ZM9.37109 13.373C10.1521 12.592 11.4182 12.5921 12.1992 13.373L16.4424 17.6152C17.2234 18.3963 17.2234 19.6633 16.4424 20.4443C15.6614 21.2251 14.3953 21.225 13.6143 20.4443L9.37109 16.2012C8.59025 15.4202 8.59025 14.1541 9.37109 13.373ZM51.7969 13.3721C52.5779 12.591 53.8449 12.591 54.626 13.3721C55.4067 14.153 55.4066 15.4192 54.626 16.2002L50.3828 20.4434C49.6018 21.2242 48.3357 21.2242 47.5547 20.4434C46.7737 19.6624 46.7738 18.3963 47.5547 17.6152L51.7969 13.3721ZM32 4C33.1046 4 34 4.89543 34 6V12C34 13.1046 33.1046 14 32 14C30.8954 14 30 13.1046 30 12V6C30 4.89543 30.8954 4 32 4ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    const icon_sunset_down_arrow = "M63.998 64H63.9883V63.9902H63.998V64ZM40.4561 46.4277C41.8765 45.5754 43.7196 46.0359 44.5723 47.4561C45.4246 48.8767 44.9643 50.7197 43.5439 51.5723L33.5439 57.5723C32.5939 58.1422 31.4061 58.1423 30.4561 57.5723L20.4561 51.5723C19.0359 50.7196 18.5754 48.8765 19.4277 47.4561C20.2802 46.0358 22.1234 45.5757 23.5439 46.4277L32 51.501L40.4561 46.4277ZM0.00976562 0.00976562H0V0H0.00976562V0.00976562Z"
    Container({ color: Color.Transparent }) {
        UseStyle(imageStyle)
        ImageByPathSVG(icon_sunset, {
            overlay: true,
            foreground: Color.create(0xF7CE00)
        }) {
            UseStyle(imageStyle)
        }
        UseStyle(imageStyle)
        ImageByPathSVG(icon_sunset_down_arrow, {
            overlay: true,
            foreground: Color.create(0xFFFFFF)
        }) {
            UseStyle(imageStyle)
        }
    }
}

@memo
function ConditionIcon(
    condition: string,
    imageStyle?: ImageStyle
): void {
    switch (condition) {
        case "loading":
        default:
        case "sunny": {
            // Image(media.sunny, imageStyle)
            Sunny(imageStyle)
            break
        }
        case "partly_cloudy": {
            // Image(media.partlyCloudyDay, imageStyle)
            PartlyCloudy(imageStyle)
            break
        }
        case "cloudy": {
            // Image(media.cloudy, imageStyle)
            Cloudy(imageStyle)
            break
        }
        case "rainy": {
            // Image(media.rainy, imageStyle)
            Rainy(imageStyle)
            break
        }
        case "stormy": {
            // Image(media.stormy, imageStyle)
            Stormy(imageStyle)
            break
        }
        case "snowy": {
            // Image(media.snowy, imageStyle)
            Snowy(imageStyle)
            break
        }
        case "foggy": {
            // Image(media.foggy, imageStyle)
            Foggy(imageStyle)
            break
        }
        case "windy": {
            // Image(media.windy, imageStyle)
            Windy(imageStyle)
            break
        }
        case "clear_night": {
            // Image(media.clearNight, imageStyle)
            ClearNight(imageStyle)
            break
        }
        case "sunrise": {
            // Image(media.sunrise, imageStyle)
            Sunrise(imageStyle)
            break
        }
        case "sunset": {
            // Image(media.sunset, imageStyle)
            Sunset(imageStyle)
            break
        }
    }
}

function formatLocation(location: string, compact: boolean = false): string {
    if (compact) {
        let compactLocation: string | undefined = location.split(',').map((it: string) => { return it.trim() }).pop()
        if (compactLocation !== undefined && compactLocation.length > 0) location = compactLocation
    }
    return `${location}`
}

function formatTemp(value: number, unit: string): string {
    return `${Math.round(value)}\u00B0`
}

function formatTime(
    date: Date,
    useMilitaryTime: boolean = true
): string {
    let h = date.getHours()
    let m = date.getMinutes()
    if (!useMilitaryTime) {
        if (h === 0) h = 12
        if (h >= 13) h = h - 12
    }
    return `${h < 10 ? '0' : ''}${h}:${m < 10 ? '0' : ''}${m}`
}

// const daysOfWeek: string[] = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
const daysOfWeek: string[] = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

function formatDate(
    date: Date
): string {
    // TODO: panda native crash
    // try {
    //     return date.toLocaleDateString();
    // } catch (error) { }
    return daysOfWeek[date.getDay()]
}

function formatPM25(
    pm25?: number
): string {
    if (pm25 !== undefined) {
        if (pm25 <= 12) return "Air Quality: Good"
        if (pm25 <= 35) return "Air Quality: Fair"
        if (pm25 <= 55) return "Air Quality: Moderate"
        if (pm25 <= 150) return "Air Quality: Poor"
        if (pm25 <= 250) return "Air Quality: Very poor"
        return "Air Quality: Extremely poor"
    }
    return "Air Quality:--"
}

function formatTimeFrame(
    date: Date
): string {
    const hour = date.getHours()
    if (hour < 5) return "凌晨"
    if (hour < 9) return "早上"
    if (hour < 11) return "上午"
    if (hour < 13) return "中午"
    if (hour < 17) return "下午"
    if (hour < 19) return "傍晚"
    return "晚上"
}

