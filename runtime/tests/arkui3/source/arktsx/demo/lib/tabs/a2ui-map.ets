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
import { Column, Container, Color, SizePolicy, withTheme, stroke, AmbientContext } from "arktsx.ui"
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

// A standalone demo has no local SMARTY server. Send the same Map component
// through the A2UI reader so zoom, pan and marker rendering use the real widget.
const LOCAL_MAP = `{
    "version":"v0.9",
    "updateComponents":{"surfaceId":"map","components":[{
        "id":"root", "component":"Map", "center":[31.2304,121.4737], "zoom":14,
        "markers":[
            [31.2304,121.4737,"Shanghai Center"],
            [31.2350,121.4700,"Golden Dragon Restaurant"],
            [31.2250,121.4800,"Lotus Garden"],
            [31.2320,121.4650,"Bamboo Cafe"],
            [31.2280,121.4850,"Grand Hotel"]
        ]
    }]}
}`

/** Remote map that connects to SMARTY WebSocket server at /ws/map */
class RemoteMapStream extends StreamedApp {
    private stream: SmartyInteractiveStream
    private connectionPromise: Promise<void>
    private local = false
    private received = false

    constructor(httpClient: HttpClient) {
        super("map")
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
    }

    protected enqueueInitialCommands(): void {
        // Wait for the first remote command before choosing a surface.
    }

    protected processAction(action: ServerAction): void {
        if (this.local) return
        this.stream.write(action.toJson()).catch(err => console.error("[RemoteMapStream] Failed to send action:", err))
    }

    async read(): Promise<jsonx.JsonElement | undefined> {
        if (this.local) return super.read()
        try {
            await this.connectionPromise
            const element = await this.stream.read()
            if (element !== undefined) {
                this.received = true
                return element
            }
        } catch (error) {
            console.warn(`[RemoteMapStream] ${error}`)
        }
        // Never mix local commands with a partially received remote surface.
        if (this.received) return undefined
        this.local = true
        console.log("[RemoteMapStream] Using local restaurant map")
        this.enqueueSurfaceCreate(false)
        this.enqueueCommand(LOCAL_MAP)
        return super.read()
    }

    dispose(): void {
        this.stream.close()
        super.dispose()
    }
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
                SurfacesFromReader(remoteStream, remoteStream, false)
            }
        }

    }
}
