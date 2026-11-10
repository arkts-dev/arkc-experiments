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
    RepeatByArray,
    remember,
    rememberDisposable,
    rememberMutableState,
    toCallsiteID,
} from 'arkui.incremental.runtime'
import {
    Column,
    Row,
    Button,
    ButtonCornersType,
    ButtonViewType,
    ButtonSizeType,
    TextField,
    rememberTextFieldState,
    Color,
    indents,
    Text,
    SizePolicy,
    Container,
    Divider,
    DividerAxis,
    ScrollableColumn,
    withTheme,
    AmbientContext,
    IconByPathSVG,
    RoundedCorners,
    tr,
    SvgIcons,
} from "arktsx.ui"
import { StreamedApp, SurfacesFromReader, SurfaceReaderScope, ServerAction, currentSurfaceManager, Surface, A2UIThemeLight, A2UIThemeDark } from "arktsx.a2ui"
import { Reader, Writer, readFileSync } from "arktsx.io"
import { LOREM_IPSUM } from "../lorem"
import { Title } from "../utils/headers"
import { $r } from '../res/resources'

interface Example {
    name: string
    jsonl: string
}

/**
 * Build stocks chart JSONL with proper JSON escaping for embedded series data.
 * Uses JSON.stringify to handle quote escaping in nested JSON strings.
 */
function buildStocksJSONL(separate: boolean = false): string {
    // Series data as JSON strings (values only, timestamps will be sequential)
    const goog = '{"name":"GOOG","color":"#FF6B6B","values":[299.02,289.2,289.59,280.74,273.76,273.14,286.86,294.9,294.46,297.66,303.93,314.74,316.37,315.72,319.21,330.58,334.47,332.77,339.4,335.4,330.47,337.73],"timestamps":[1774224000000,1774310400000,1774396800000,1774483200000,1774569600000,1774828800000,1774915200000,1775001600000,1775088000000,1775433600000,1775520000000,1775606400000,1775692800000,1775779200000,1776038400000,1776124800000,1776211200000,1776297600000,1776384000000,1776643200000,1776729600000,1776816000000]}'
    const aapl = '{"name":"AAPL","color":"#00B4D8","values":[251.49,251.64,252.62,252.89,248.8,246.63,253.79,255.63,255.92,258.86,253.5,258.9,260.49,260.48,259.2,258.83,266.43,263.4,270.23,273.05,266.17,273.17],"timestamps":[1774224000000,1774310400000,1774396800000,1774483200000,1774569600000,1774828800000,1774915200000,1775001600000,1775088000000,1775433600000,1775520000000,1775606400000,1775692800000,1775779200000,1776038400000,1776124800000,1776211200000,1776297600000,1776384000000,1776643200000,1776729600000,1776816000000]}'
    const tsla = '{"name":"TSLA","color":"#4ECD60","values":[380.85,383.03,385.95,372.11,361.83,355.28,371.75,381.26,360.59,352.82,346.65,343.25,345.62,348.95,352.42,364.2,391.95,388.9,400.62,392.5,386.42,387.5],"timestamps":[1774224000000,1774310400000,1774396800000,1774483200000,1774569600000,1774828800000,1774915200000,1775001600000,1775088000000,1775433600000,1775520000000,1775606400000,1775692800000,1775779200000,1776038400000,1776124800000,1776211200000,1776297600000,1776384000000,1776643200000,1776729600000,1776816000000]}'

    const series: string[] = [goog, aapl, tsla]
    const seriesJson = JSON.stringify(series)

    const createSurface = '{"version":"v0.9","createSurface":{"surfaceId":"stocks","catalogId":"demo","theme":"A2UI","sendDataModel":true}}'
    const updateData = '{"version":"v0.9","updateDataModel":{"surfaceId":"stocks","path":"/series","value":' + seriesJson + '}}'
    const updateComponents = '{"version":"v0.9","updateComponents":{"surfaceId":"stocks","components":[{"id":"root","component":"Stocks","series":{"path":"/series"},"title":"Stock Prices","description":"'+ LOREM_IPSUM.substring(0, LOREM_IPSUM.length / 2) + '.","chartType":"area","showGrid":true,"showLegend":true,"showDots":false,' + (separate ? '"separate":true' : '"separate":false') + '}]}}'

    return createSurface + '\n' + updateData + '\n' + updateComponents
}

/**
 * Simple writer that logs server actions to console.
 */
class LogWriter implements Writer<jsonx.JsonElement> {
    async write(element: jsonx.JsonElement): Promise<int> {
        console.log("[Playground] Server action received:", JSON.stringifyJsonElement(element))
        // Try to parse as ServerAction for better logging
        const action = ServerAction.fromJSON(element)
        if (action !== undefined) {
            console.log(`[Playground] Action name: ${action.name}, context keys: ${Array.from(action.context.keys())}`)
        }
        return 1
    }

    close(): void {
        console.log("[Playground] LogWriter closed")
    }
}

/**
 * Playground app that reads JSONL commands from a string.
 * Extends StreamedApp to reuse command queue and reading logic.
 */
class PlaygroundApp extends StreamedApp {
    private createdSurfaceIds: Set<string> = new Set<string>()

    constructor() {
        super("playground", "demo", "A2UI")
    }

    protected enqueueInitialCommands(): void {
        // No initial commands - UI will be loaded via loadJSONL
    }

    protected processAction(action: ServerAction): void {
        // Actions are handled by LogWriter, but we still need to implement abstract method
        console.log(`[PlaygroundApp] processAction: ${action.name}`)
    }

    /**
     * Load JSONL string, parse line by line, and enqueue commands.
     * Empty lines and comment lines starting with '#' are ignored.
     */
    loadJSONL(jsonl: string): void {
        this.clearQueue() // Clear any previous commands
        const lines = jsonl.split('\n')

        // First pass: collect surface IDs from createSurface commands in the new JSONL
        const newSurfaceIds = new Set<string>()
        for (const line of lines) {
            const trimmed = line.trim()
            if (trimmed.length === 0 || trimmed.startsWith('#')) {
                continue
            }
            try {
                const element = JSON.parseJsonElement(trimmed)
                // Check if this is a createSurface command
                const createSurfaceElem = element.tryGetElement('createSurface')
                if (createSurfaceElem && createSurfaceElem.jsonType === jsonx.JsonType.JsonObject) {
                    const surfaceIdElem = createSurfaceElem.tryGetElement('surfaceId')
                    if (surfaceIdElem && surfaceIdElem.jsonType === jsonx.JsonType.JsonString) {
                        const surfaceId = surfaceIdElem.asString()
                        newSurfaceIds.add(surfaceId)
                    }
                }
            } catch (e) {
                // Ignore parsing errors in first pass, will be caught in second pass
                console.log(`[PlaygroundApp] First pass parse error (ignored): ${e}`)
            }
        }

        // Combine previously created surface IDs with new ones (to delete all)
        const allSurfaceIds = new Set<string>()
        const createdArray = Array.from(this.createdSurfaceIds.values())
        for (let i = 0; i < createdArray.length; i++) {
            allSurfaceIds.add(createdArray[i])
        }
        const newArray = Array.from(newSurfaceIds.values())
        for (let i = 0; i < newArray.length; i++) {
            allSurfaceIds.add(newArray[i])
        }

        // Send delete commands for all surface IDs
        const allIdsArray = Array.from(allSurfaceIds.values())
        for (let i = 0; i < allIdsArray.length; i++) {
            const surfaceId = allIdsArray[i]
            const deleteCommand = `{"version": "v0.9", "deleteSurface": {"surfaceId": "${surfaceId}"}}`
            try {
                this.enqueueCommand(deleteCommand)
                console.log(`[PlaygroundApp] Sent delete command for surface: ${surfaceId}`)
            } catch (e) {
                console.error(`[PlaygroundApp] Failed to create delete command for ${surfaceId}:`, e)
            }
        }

        // Update tracked surface IDs: clear old, add new
        this.createdSurfaceIds.clear()
        const newIdsArray = Array.from(newSurfaceIds.values())
        for (let i = 0; i < newIdsArray.length; i++) {
            this.createdSurfaceIds.add(newIdsArray[i])
        }

        // Second pass: enqueue all commands
        let validCount = 0
        for (const line of lines) {
            const trimmed = line.trim()
            if (trimmed.length === 0 || trimmed.startsWith('#')) {
                continue
            }
            try {
                this.enqueueCommand(trimmed)
                validCount++
            } catch (e) {
                console.error(`[PlaygroundApp] Failed to parse JSON line: ${trimmed}`, e)
            }
        }
        console.log(`[PlaygroundApp] Enqueued ${validCount} commands (deleted ${allSurfaceIds.size} surfaces)`)
    }

    clear(): void {
        // Clear any pending commands first
        this.clearQueue()

        // Delete all tracked surfaces
        const createdArray = Array.from(this.createdSurfaceIds.values())
        for (let i = 0; i < createdArray.length; i++) {
            const surfaceId = createdArray[i]
            const deleteCommand = `{"version": "v0.9", "deleteSurface": {"surfaceId": "${surfaceId}"}}`
            try {
                this.enqueueCommand(deleteCommand)
                console.log(`[PlaygroundApp] Clear: sent delete command for surface: ${surfaceId}`)
            } catch (e) {
                console.error(`[PlaygroundApp] Clear: failed to create delete command for ${surfaceId}:`, e)
            }
        }
        this.createdSurfaceIds.clear()
    }
}

@memo
function PlaygroundSurface(app: PlaygroundApp) {
    const writer = remember(() => new LogWriter())
    SurfaceReaderScope(app, writer, false) {
        // Surface will be rendered by SurfaceReaderScope's default rendering
        // We need to provide content that renders surfaces
        // Use the default rendering from SurfacesFromReader
        const manager = currentSurfaceManager()
        Column({sizePolicy: SizePolicy.Wrapped}) {
            RepeatByArray(manager.surfaceIds.value,
            (id: string, index: int) => toCallsiteID(id),
            (id: string, index: int) => { Surface(id) })
        }
    }
}


@memo
export function TabA2UIPlayground(): void {
    const app = rememberDisposable(() => {
        console.log("[TabA2UIPlayground] creating PlaygroundApp")
        return new PlaygroundApp()
    }, (app?: PlaygroundApp) => {
        console.log("[TabA2UIPlayground] disposing PlaygroundApp")
        app?.dispose()
    })

    const jsonlInput = rememberTextFieldState("")
    const errorMessage = rememberMutableState<string | undefined>(undefined)
    const dark = rememberMutableState(false)
    const context = AmbientContext()

    const theme_mock_v1 = readFileSync("assets/" + $r.raw.json.themeMockV1).replaceAll(' ', '').replaceAll('\n', '')
    const theme_mock_v2 = readFileSync("assets/" + $r.raw.json.themeMockV2).replaceAll(' ', '').replaceAll('\n', '')
    const theme_mock_v3 = readFileSync("assets/" + $r.raw.json.themeMockV3).replaceAll(' ', '').replaceAll('\n', '')
    const theme_mock_v4 = readFileSync("assets/" + $r.raw.json.themeMockV4).replaceAll(' ', '').replaceAll('\n', '')
    const theme_mock_v5 = readFileSync("assets/" + $r.raw.json.themeMockV5).replaceAll(' ', '').replaceAll('\n', '')
    const theme_mock_v6 = readFileSync("assets/" + $r.raw.json.themeMockV6).replaceAll(' ', '').replaceAll('\n', '')
    const theme_mock_v7 = readFileSync("assets/" + $r.raw.json.themeMockV7).replaceAll(' ', '').replaceAll('\n', '')
    const theme_mock_v8 = readFileSync("assets/" + $r.raw.json.themeMockV8).replaceAll(' ', '').replaceAll('\n', '')

    // Example JSONL snippets
    const examples: Example[] = [
        {
            name: "calculator",
            jsonl: `{"version": "v0.9", "createSurface": {"surfaceId": "calculator", "catalogId": "fooBar", "theme": "A2UI", "sendDataModel": true}}
{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "row5", "component": "Row", "children": ["btnClear"]}, {"id": "btnClear", "component": "Button", "children": ["textClear"], "action": {"event": {"name": "buttonClick", "context": {"value": "C"}}}}, {"id": "textClear", "component": "Text", "text": "C"}]}}
{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "root", "component": "Column", "children": ["display", "row1", "row2", "row3", "row4", "row5"]}]}}`
        },
        {
            name: "stocks",
            jsonl: buildStocksJSONL()
        },
        {
            name: "stocks-separated",
            jsonl: buildStocksJSONL(true)
        },
        {
            name: "weather",
            jsonl: `{"version": "v0.9", "createSurface": {"surfaceId": "weather", "catalogId": "demo", "theme": "A2UI", "sendDataModel": true}}
{"version": "v0.9", "updateComponents": {"surfaceId": "weather", "components": [{"id": "root", "component": "Column", "children": ["weather1"]}, {"id": "weather1", "component": "Weather", "temperature": 24, "condition": "partly_cloudy", "location": "Shenzhen", "unit": "C", "humidity": 72, "windSpeed": 15, "windSpeedUnit": "km/h", "forecastDays": ["Mon","Tue","Wed","Thu","Fri"], "forecastTemps": ["24","22","20","23","26"], "forecastConditions": ["partly_cloudy","cloudy","rainy","partly_cloudy","sunny"]}]}}`
        },
        {
            name: "theme-maker",
            jsonl:` { "version": "v0.9", "createSurface": { "surfaceId": "theme-maker", "catalogId": "fooBar", "theme": "A2UI"}}
{"version":"v0.9","updateComponents":{"surfaceId":"theme-maker","components":[{"id":"root","component":"List","justify":"stretch","align":"center","children":["row1"]},{"id":"row1","component":"Row","justify":"stretch","align":"center","children":["column1","column2"]},{"id":"column1","component":"Column","children":["theme-container-1","theme-container-2","theme-container-3","theme-container-4","theme-container-5"]},{"id":"column2","component":"Column","children":["theme-container-6","theme-container-7","theme-container-8","theme-container-9","theme-container-10"]},{"id":"flight-0-main","component":"Column","justify":"stretch","align":"stretch","children":["flight-0-title","flight-0-route-book-row","flight-0-divider","flight-0-times"]},{"id":"flight-0-main-alt","component":"Column","justify":"stretch","align":"stretch","children":["flight-0-title-alt","flight-0-route-book-row-alt","flight-0-divider","flight-0-times-alt"]},{"id":"flight-0-title","component":"Text","text":"Moscow→Rome","variant":"h4"},{"id":"flight-0-title-alt","component":"Text","text":"Moscow-Copenhagen-Rome","variant":"h4"},{"id":"flight-0-caption","component":"Text","text":"Tue,Apr21","variant":"h5"},{"id":"flight-0-caption-alt","component":"Text","text":"Mon,July2","variant":"h5"},{"id":"flight-0-price-text","component":"Text","text":"¥5610","variant":"h1"},{"id":"flight-0-price-text-alt","component":"Text","text":"¥15470","variant":"h1"},{"id":"flight-0-route-book-row","component":"Row","justify":"spaceBetween","align":"start","children":["flight-0-caption","flight-0-price-text"]},{"id":"flight-0-route-book-row-alt","component":"Row","justify":"spaceBetween","align":"start","children":["flight-0-caption-alt","flight-0-price-text-alt"]},{"id":"flight-0-times-0-departure","component":"Text","text":"06:50","variant":"h2"},{"id":"flight-0-times-0-departure-code","component":"Text","text":"DME","variant":"h4"},{"id":"flight-0-times-0-duration","component":"Text","text":"3h6m","variant":"h5"},{"id":"flight-0-times-0-arrival","component":"Text","text":"09:56","variant":"h2"},{"id":"flight-0-times-0-arrival-code","component":"Text","text":"FCO","variant":"h4"},{"id":"flight-0-times-0-departure-alt","component":"Text","text":"12:40","variant":"h2"},{"id":"flight-0-times-0-departure-code-alt","component":"Text","text":"DME","variant":"h4"},{"id":"flight-0-times-0-duration-alt","component":"Text","text":"2h24m","variant":"h5"},{"id":"flight-0-times-0-arrival-alt","component":"Text","text":"15:42","variant":"h2"},{"id":"flight-0-times-0-arrival-code-alt","component":"Text","text":"CPH","variant":"h4"},{"id":"flight-1-times-0-departure-alt","component":"Text","text":"20:09","variant":"h2"},{"id":"flight-1-times-0-departure-code-alt","component":"Text","text":"CPH","variant":"h4"},{"id":"flight-1-times-0-duration-alt","component":"Text","text":"1h57m","variant":"h5"},{"id":"flight-1-times-0-arrival-alt","component":"Text","text":"22:06","variant":"h2"},{"id":"flight-1-times-0-arrival-code-alt","component":"Text","text":"FCO","variant":"h4"},{"id":"flight-0-0-row","component":"Row","justify":"stretch","align":"center","children":["flight-0-times-0-departure","flight-0-times-0-departure-code","flight-0-times-0-duration","flight-0-times-0-arrival","flight-0-times-0-arrival-code"]},{"id":"flight-0-times-alt","component":"Column","justify":"stretch","align":"center","weight":2,"children":["flight-0-0-row-alt","flight-0-1-row-alt"]},{"id":"flight-0-0-row-alt","component":"Row","justify":"stretch","align":"center","children":["flight-0-times-0-departure-alt","flight-0-times-0-departure-code-alt","flight-0-times-0-duration-alt","flight-0-times-0-arrival-alt","flight-0-times-0-arrival-code-alt"]},{"id":"flight-0-1-row-alt","component":"Row","justify":"stretch","align":"center","children":["flight-1-times-0-departure-alt","flight-1-times-0-departure-code-alt","flight-1-times-0-duration-alt","flight-1-times-0-arrival-alt","flight-1-times-0-arrival-code-alt"]},{"id":"flight-0-times","component":"Column","justify":"stretch","align":"center","weight":2,"children":["flight-0-0-row"]},{"id":"flight-0-divider","component":"Divider","axis":"horizontal"},{"id":"card1","component":"Card","child":"flight-0-main"},{"id":"card2","component":"Card","child":"flight-0-main-alt"},{"id":"card3","component":"Card","child":"flight-0-main"},{"id":"card4","component":"Card","child":"flight-0-main-alt"},{"id":"card5","component":"Card","child":"flight-0-main"},{"id":"card6","component":"Card","child":"flight-0-main-alt"},{"id":"card7","component":"Card","child":"flight-0-main"},{"id":"card8","component":"Card","child":"flight-0-main-alt"},{"id":"card9","component":"Card","child":"flight-0-main"},{"id":"card10","component":"Card","child":"flight-0-main"},{"id":"theme-container-1","component":"ThemeContainer","theme":"","child":"card1"},{"id":"theme-container-2","component":"ThemeContainer","theme":${theme_mock_v1},"child":"card2"},{"id":"theme-container-3","component":"ThemeContainer","theme":${theme_mock_v2},"child":"card3"},{"id":"theme-container-4","component":"ThemeContainer","theme":${theme_mock_v3},"child":"card4"},{"id":"theme-container-5","component":"ThemeContainer","theme":${theme_mock_v4},"child":"card5"},{"id":"theme-container-6","component":"ThemeContainer","theme":${theme_mock_v5},"child":"card6"},{"id":"theme-container-7","component":"ThemeContainer","theme":${theme_mock_v6},"child":"card7"},{"id":"theme-container-8","component":"ThemeContainer","theme":${theme_mock_v7},"child":"card8"},{"id":"theme-container-9","component":"ThemeContainer","theme":${theme_mock_v8},"child":"card9"},{"id":"theme-container-10","component":"ThemeContainer","theme":"","child":"card10"}]}}`
        }
    ]

    Column({ contentGap: 10, padding: indents(20), sizePolicy: SizePolicy.Stretched }) {
        Title("a2ui-playground-title")
        Divider({ axis: DividerAxis.Horizontal })

        Row({ contentGap: 8, sizePolicy: SizePolicy.Wrapped }) {
            Text(tr("examples"), { fontSize: 12 })
            RepeatByArray(examples,
                (example: Example, index: int) => index,
                (example: Example, index: int) => {
                    Button({
                        buttonCorners: ButtonCornersType.Rounded,
                        buttonView: ButtonViewType.Outlined,
                        buttonSize: ButtonSizeType.Small,
                        onClick: () => {
                            jsonlInput.text = example.jsonl
                        }
                    }, () => {
                        Text(tr(example.name))
                    })
                }
            )

            Button({
                buttonCorners: ButtonCornersType.Rounded,
                buttonView: ButtonViewType.Filled,
                onClick: () => {
                    errorMessage.value = undefined
                    try {
                        app.loadJSONL(jsonlInput.text)
                    } catch (e) {
                        errorMessage.value = `Error: ${e}`
                        console.error("[TabA2UIPlayground] Failed to load JSONL:", e)
                    }
                }
            }, () => {
                Text(tr("render"))
            })

            Button({
                buttonCorners: ButtonCornersType.Rounded,
                buttonView: ButtonViewType.Outlined,
                onClick: () => {
                    jsonlInput.text = ""
                    app.clear()
                }
            }, () => {
                Text(tr("clear"))
            })

            // Theme toggle button (sun/moon)
            Container({
                width: 24,
                height: 24,
                color: Color.Transparent,
                corners: RoundedCorners.Circle,
                onClick: () => {
                    dark.value = !dark.value
                }
            }) {
                IconByPathSVG(14, dark.value ? SvgIcons.Sun : SvgIcons.Moon, { foreground: Color.SteelBlue })
            }

            // Copy button
            Container({
                width: 24,
                height: 24,
                color: Color.Transparent,
                corners: RoundedCorners.Circle,
                onClick: () => {
                    const text = jsonlInput.text
                    if (text.length > 0) {
                        context.copyToClipboard(text).catch((e: Error) => {
                            console.error("[TabA2UIPlayground] Failed to copy to clipboard:", e)
                            errorMessage.value = `Copy failed: ${e.message}`
                        })
                    }
                }
            }) {
                IconByPathSVG(14, SvgIcons.Copy, { foreground: Color.SteelBlue })
            }

            // Paste button
            Container({
                width: 24,
                height: 24,
                color: Color.Transparent,
                corners: RoundedCorners.Circle,
                onClick: () => {
                    context.getClipboardText().then((text: string) => {
                        jsonlInput.text = text
                    }).catch((e: Error) => {
                        console.error("[TabA2UIPlayground] Failed to paste from clipboard:", e)
                        errorMessage.value = `Paste failed: ${e.message}`
                    })
                }
            }) {
                IconByPathSVG(14, SvgIcons.Paste, { foreground: Color.SteelBlue })
            }
        }

        Container({ height: 100, color: Color.White, padding: indents(5) }) {
            TextField(jsonlInput, {
                multiline: true,
                copyable: true,
                pasteable: true,
                placeholderText: '{"version":"v0.9","createSurface":{"surfaceId":"test","catalogId":"demo","theme":"A2UI","sendDataModel":true}}\n{"version":"v0.9","updateComponents":...}',
                widthSpec: "100%",
                heightSpec: "100%",
            })
        }



        if (errorMessage.value !== undefined) {
            Text(errorMessage.value!, { color: Color.Red, fontSize: 12 })
        }

        Divider({ axis: DividerAxis.Horizontal })
        Text(tr("rendered-surface"), { fontSize: 14 })

        // Render surface area
        ScrollableColumn({
            color: Color.gray(240),
            padding: indents(10),
            sizePolicy: SizePolicy.Stretched
        }) {
            withTheme(dark.value ? A2UIThemeDark : A2UIThemeLight) {
                PlaygroundSurface(app)
            }
        }
    }
}
