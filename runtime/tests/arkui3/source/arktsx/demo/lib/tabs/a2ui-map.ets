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
import { rememberDisposable } from 'arkui.incremental.runtime'
import { Column, Row, Text, Container, Color, SizePolicy, withTheme, Spacer, indents, roundedCorners, stroke, AmbientContext, tr } from "arktsx.ui"
import { Title } from "../utils/headers"
import {
    ResponseMode,
    SurfacesFromReader,
    ServerAction,
    StreamedApp,
    SmartyInteractiveStream,
    A2UIThemeLight,
    type LLMConfig,
} from "arktsx.a2ui"
import { HttpClient } from "arktsx.http-client"

interface Restaurant {
    name: string
    latitude: number
    longitude: number
}

/**
 * Sample restaurant data similar to smarty-websocket-server.ts
 */
const restaurants: Restaurant[] = [
    { name: "Shanghai Center", latitude: 31.2304, longitude: 121.4737 },
    { name: "Golden Dragon Restaurant", latitude: 31.2350, longitude: 121.4700 },
    { name: "Lotus Garden", latitude: 31.2250, longitude: 121.4800 },
    { name: "Bamboo Cafe", latitude: 31.2320, longitude: 121.4650 },
    { name: "Grand Hotel", latitude: 31.2280, longitude: 121.4850 }
]

/** Remote map that connects to SMARTY WebSocket server at /ws/map */
class RemoteMapStream extends StreamedApp {
    private stream: SmartyInteractiveStream
    private connectionPromise: Promise<void>
    private incomingCount: int = 0
    private outgoingCount: int = 0

    constructor(httpClient: HttpClient) {
        super("map", "fooBar", "A2UI")
        console.log("[RemoteMapStream] initializing")
        this.stream = new SmartyInteractiveStream("ws://localhost:4000/ws/map", httpClient)
        const llmConfig: LLMConfig = {
            endpoint: "https://api.deepseek.com/v1",
            key: "mock-key",
            model: "deepseek-v4-flash",
            parameters: { temperature: 0.7 }
        }
        // Use convenience method: connect + send query in one call
        this.connectionPromise = this.stream.connectWithQuery(llmConfig, "Create an interactive map UI with markers", {
            stream: true,
            respond: ResponseMode.A2UI
        })
        this.connectionPromise.catch(err => console.error("[RemoteMapStream] Connection error:", err))
    }

    protected enqueueInitialCommands(): void {
        // No initial commands - UI will come from SMARTY server
    }

    protected processAction(action: ServerAction): void {
        // Forward actions to SMARTY server
        this.outgoingCount++
        console.log(`[RemoteMapStream] OUT #${this.outgoingCount} ${new Date().toISOString()} action: ${action.name}`)
        if (action.context.size > 0) {
            console.log(`[RemoteMapStream]   context size: ${action.context.size}`)
        }
        this.stream.write(action.toJson()).catch(err => console.error("[RemoteMapStream] Failed to send action:", err))
    }

    async read(): Promise<jsonx.JsonElement | undefined> {
        try {
            // Wait for connection to be established first
            await this.connectionPromise
            const element = await this.stream.read()
            if (element !== undefined) {
                this.incomingCount++
                console.log(`[RemoteMapStream] IN #${this.incomingCount} ${new Date().toISOString()} type: ${element.jsonType}`)
                // Log more details for certain types
                if (element.jsonType === jsonx.JsonType.JsonObject) {
                    const typeElem = element.tryGetElement('type')
                    if (typeElem && typeElem.jsonType === jsonx.JsonType.JsonString) {
                        console.log(`[RemoteMapStream]   message type: ${typeElem.asString()}`)
                    }
                }
            } else {
                console.log(`[RemoteMapStream] IN EOF`)
            }
            return element
        } catch (error) {
            console.error(`[RemoteMapStream] Error in read: ${error}`)
            // Return undefined to signal end of stream on error
            return undefined
        }
    }

    override dispose(): void {
        console.log(`[RemoteMapStream] traffic summary: ${this.incomingCount} incoming, ${this.outgoingCount} outgoing`)
        this.stream.close()
        super.dispose()
    }
}

@memo
function RemoteMapSurface(remoteStream: RemoteMapStream) {
    console.log("[RemoteMapSurface] rendering")
    SurfacesFromReader(remoteStream, remoteStream, false)
}


@memo
export function TabA2UIMap(): void {
    const ambient = AmbientContext()
    const remoteStream = rememberDisposable(() => {
        console.log("[TabA2UIMap] creating new RemoteMapStream")
        return new RemoteMapStream(ambient.getHttpClient())
    }, (stream?: RemoteMapStream) => {
        console.log("[TabA2UIMap] disposing RemoteMapStream")
        stream?.dispose()
    })

    Column({ color: Color.Transparent, sizePolicy: SizePolicy.Stretched }) {
        Title("a2ui-map-title", Color.DarkBlue)

        Container({
            stroke: stroke(2, Color.Gray),
            clippable: true,
            minHeight: 400
        }) {
            withTheme(A2UIThemeLight) {
                RemoteMapSurface(remoteStream)
            }
        }

    }
}
