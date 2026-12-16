/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// A2UI Games — pure-DSL games rendered entirely by the A2UI engine.
// All game logic (moves, rotation, drop/lock, dino run/jump/collision)
// lives in the JSONL DataModel + expressions; this tab only feeds the
// JSONL lines once, exactly like a server/LLM streaming them.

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
    Color,
    indents,
    Text,
    SizePolicy,
    ScrollableColumn,
    withTheme,
} from "arktsx.ui"
import {
    StreamedApp,
    SurfaceReaderScope,
    ServerAction,
    currentSurfaceManager,
    Surface,
    A2UIThemeLight,
} from "arktsx.a2ui"
import { Writer, readFileSync } from "arktsx.io"

const BLOCKS_JSONL: string = "resources/json/a2ui_blocks.jsonl"
const DINO_JSONL: string = "resources/json/a2ui_dino.jsonl"

class LogWriter implements Writer<jsonx.JsonElement> {
    async write(element: jsonx.JsonElement): Promise<int> {
        console.log("[GamesApp] Server action received:", JSON.stringifyJsonElement(element))
        const action = ServerAction.fromJSON(element)
        if (action !== undefined) {
            console.log(`[GamesApp] Action name: ${action.name}, context keys: ${Array.from(action.context.keys())}`)
        }
        return 1
    }

    close(): void {
        console.log("[GamesApp] LogWriter closed")
    }
}

/**
 * Games app: streams pre-generated JSONL into the A2UI engine.
 * No game logic — the games are pure DataModel + expression DSL.
 */
class GamesApp extends StreamedApp {
    private createdSurfaceIds: Set<string> = new Set<string>()

    constructor() {
        super("games", "ohos.a2ui.extended.catalog", "A2UI")
    }

    protected enqueueInitialCommands(): void {
        // UI is loaded via loadJSONL
    }

    protected processAction(action: ServerAction): void {
        console.log(`[GamesApp] processAction: ${action.name}`)
    }

    loadJSONL(jsonl: string): void {
        this.clearQueue()
        const lines = jsonl.split('\n')

        // First pass: collect surface IDs from createSurface commands
        const newSurfaceIds = new Set<string>()
        for (const line of lines) {
            const trimmed = line.trim()
            if (trimmed.length === 0 || trimmed.startsWith('#')) {
                continue
            }
            try {
                const element = JSON.parseJsonElement(trimmed)
                const createSurfaceElem = element.tryGetElement('createSurface')
                if (createSurfaceElem !== undefined && createSurfaceElem.jsonType === jsonx.JsonType.JsonObject) {
                    const surfaceIdElem = createSurfaceElem.tryGetElement('surfaceId')
                    if (surfaceIdElem !== undefined && surfaceIdElem.jsonType === jsonx.JsonType.JsonString) {
                        newSurfaceIds.add(surfaceIdElem.asString())
                    }
                }
            } catch (e) {
                console.log(`[GamesApp] First pass parse error (ignored): ${e}`)
            }
        }

        // Delete previously created surfaces
        const createdArray = Array.from(this.createdSurfaceIds.values())
        for (let i = 0; i < createdArray.length; i++) {
            const surfaceId = createdArray[i]
            this.enqueueCommand(`{"version": "v0.9", "deleteSurface": {"surfaceId": "${surfaceId}"}}`)
        }

        this.createdSurfaceIds.clear()
        const newArray = Array.from(newSurfaceIds.values())
        for (let i = 0; i < newArray.length; i++) {
            this.createdSurfaceIds.add(newArray[i])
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
                console.error(`[GamesApp] Failed to parse JSON line: ${trimmed.substring(0, 60)}`, e)
            }
        }
        console.log(`[GamesApp] Enqueued ${validCount} commands (deleted ${createdArray.length} surfaces)`)
    }
}

@memo
function GamesSurface(app: GamesApp) {
    const writer = remember(() => new LogWriter())
    SurfaceReaderScope(app, writer, false) {
        const manager = currentSurfaceManager()
        Column({ sizePolicy: SizePolicy.Wrapped }) {
            RepeatByArray(manager.surfaceIds.value,
                (id: string, index: int) => toCallsiteID(id),
                (id: string, index: int) => { Surface(id) })
        }
    }
}

@memo
export function TabA2UIGames(): void {
    const app = rememberDisposable(() => {
        console.log("[TabA2UIGames] creating GamesApp")
        return new GamesApp()
    }, (a?: GamesApp) => {
        console.log("[TabA2UIGames] disposing GamesApp")
        a?.dispose()
    })

    const currentGame = rememberMutableState<string>("Blocks")

    const loadGame = (path: string, name: string): void => {
        currentGame.value = name
        try {
            const jsonl = readFileSync(path)
            app.loadJSONL(jsonl)
            console.log(`[TabA2UIGames] ${name} loaded from ${path} (${jsonl.length} bytes)`)
        } catch (e) {
            console.error(`[TabA2UIGames] Failed to load ${path}:`, e)
        }
    }

    // Auto-load Blocks once on mount (tab content is created lazily when the
    // tab is selected, so this runs exactly when the user opens the tab).
    const autoLoaded = remember(() => { loadGame(BLOCKS_JSONL, "Blocks"); return true })

    Column({ contentGap: 8, sizePolicy: SizePolicy.Stretched }) {
        Row({ contentGap: 8, padding: indents(8), sizePolicy: SizePolicy.Wrapped }) {
            Button({
                buttonCorners: ButtonCornersType.Rounded,
                buttonView: currentGame.value === "Blocks" ? ButtonViewType.Filled : ButtonViewType.Outlined,
                buttonSize: ButtonSizeType.Small,
                onClick: () => { loadGame(BLOCKS_JSONL, "Blocks") }
            }, () => {
                Text("Blocks")
            })

            Button({
                buttonCorners: ButtonCornersType.Rounded,
                buttonView: currentGame.value === "Dino" ? ButtonViewType.Filled : ButtonViewType.Outlined,
                buttonSize: ButtonSizeType.Small,
                onClick: () => { loadGame(DINO_JSONL, "Dino") }
            }, () => {
                Text("Dino")
            })
        }

        ScrollableColumn({
            color: Color.gray(240),
            sizePolicy: SizePolicy.Stretched
        }) {
            withTheme(A2UIThemeLight) {
                GamesSurface(app)
            }
        }
    }
}
