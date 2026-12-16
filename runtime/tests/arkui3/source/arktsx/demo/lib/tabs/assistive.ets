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
    Row,
    Column,
    Container,
    indents,
    DividerAxis,
    Text as ArkUI3Text,
    SizePolicy,
    withTheme,
    AmbientContext,
    tr
} from "arktsx.ui"
import {
    ResponseMode,
    SurfacesFromReader,
    ServerAction,
    DataBinding,
    Card,
    Divider,
    provideMockDynamicValueResolver,
    StreamedApp,
    SmartyInteractiveStream,
    A2UIThemeLight,
    type LLMConfig,
} from "arktsx.a2ui"
import { remember, rememberDisposable } from "arkui.incremental.runtime"
import { HttpClient } from "arktsx.http-client"
import { Title } from "../utils/headers"


/** Calculator that extends StreamedApp for a simple calculator UI */
class Calculator extends StreamedApp {
    protected currentValue: string = "0"
    protected displayValue: string = ""
    protected pendingOperation: string = ""
    protected leftOperand: number = 0

    constructor() {
        super("calculator", "fooBar", "A2UI")
        console.log("[Calculator] initializing")
    }

    protected enqueueInitialCommands(): void {
        // Full calculator stream from demos.ets
        const lines = [
            `{"version": "v0.9", "createSurface": {"surfaceId": "calculator", "catalogId": "fooBar", "theme": "A2UI", "sendDataModel": true}}`,
            `{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "root", "component": "Column", "children": ["display"]}, {"id": "display", "component": "Text", "text": {"path": "/display"}}]}}`,
            `{"version":"v0.9",  "updateDataModel": {"surfaceId":"calculator","path":"/display","value": "0"}}`,
            `{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "row1", "component": "Row", "children": ["btn7", "btn8", "btn9", "btnDivide"]}, {"id": "btn7", "component": "Button", "children": ["text7"], "action": {"event": {"name": "buttonClick", "context": {"value": "7"}}}}, {"id": "text7", "component": "Text", "text": "7"}, {"id": "btn8", "component": "Button", "children": ["text8"], "action": {"event": {"name": "buttonClick", "context": {"value": "8"}}}}, {"id": "text8", "component": "Text", "text": "8"}, {"id": "btn9", "component": "Button", "children": ["text9"], "action": {"event": {"name": "buttonClick", "context": {"value": "9"}}}}, {"id": "text9", "component": "Text", "text": "9"}, {"id": "btnDivide", "component": "Button", "children": ["textDivide"], "action": {"event": {"name": "buttonClick", "context": {"value": "/"}}}}, {"id": "textDivide", "component": "Text", "text": "/"}]}}`,
            `{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "root", "component": "Column", "children": ["display", "row1"]}]}}`,
            `{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "row2", "component": "Row", "children": ["btn4", "btn5", "btn6", "btnMultiply"]}, {"id": "btn4", "component": "Button", "children": ["text4"], "action": {"event": {"name": "buttonClick", "context": {"value": "4"}}}}, {"id": "text4", "component": "Text", "text": "4"}, {"id": "btn5", "component": "Button", "children": ["text5"], "action": {"event": {"name": "buttonClick", "context": {"value": "5"}}}}, {"id": "text5", "component": "Text", "text": "5"}, {"id": "btn6", "component": "Button", "children": ["text6"], "action": {"event": {"name": "buttonClick", "context": {"value": "6"}}}}, {"id": "text6", "component": "Text", "text": "6"}, {"id": "btnMultiply", "component": "Button", "children": ["textMultiply"], "action": {"event": {"name": "buttonClick", "context": {"value": "*"}}}}, {"id": "textMultiply", "component": "Text", "text": "*"}]}}`,
            `{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "root", "component": "Column", "children": ["display", "row1", "row2"]}]}}`,
            `{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "row3", "component": "Row", "children": ["btn1", "btn2", "btn3", "btnMinus"]}, {"id": "btn1", "component": "Button", "children": ["text1"], "action": {"event": {"name": "buttonClick", "context": {"value": "1"}}}}, {"id": "text1", "component": "Text", "text": "1"}, {"id": "btn2", "component": "Button", "children": ["text2"], "action": {"event": {"name": "buttonClick", "context": {"value": "2"}}}}, {"id": "text2", "component": "Text", "text": "2"}, {"id": "btn3", "component": "Button", "children": ["text3"], "action": {"event": {"name": "buttonClick", "context": {"value": "3"}}}}, {"id": "text3", "component": "Text", "text": "3"}, {"id": "btnMinus", "component": "Button", "children": ["textMinus"], "action": {"event": {"name": "buttonClick", "context": {"value": "-"}}}}, {"id": "textMinus", "component": "Text", "text": "-"}]}}`,
            `{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "root", "component": "Column", "children": ["display", "row1", "row2", "row3"]}]}}`,
            `{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "row4", "component": "Row", "children": ["btn0", "btnDot", "btnEquals", "btnPlus"]}, {"id": "btn0", "component": "Button", "children": ["text0"], "action": {"event": {"name": "buttonClick", "context": {"value": "0"}}}}, {"id": "text0", "component": "Text", "text": "0"}, {"id": "btnDot", "component": "Button", "children": ["textDot"], "action": {"event": {"name": "buttonClick", "context": {"value": "."}}}}, {"id": "textDot", "component": "Text", "text": "."}, {"id": "btnEquals", "component": "Button", "children": ["textEquals"], "action": {"event": {"name": "buttonClick", "context": {"value": "="}}}}, {"id": "textEquals", "component": "Text", "text": "="}, {"id": "btnPlus", "component": "Button", "children": ["textPlus"], "action": {"event": {"name": "buttonClick", "context": {"value": "+"}}}}, {"id": "textPlus", "component": "Text", "text": "+"}]}}`,
            `{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "root", "component": "Column", "children": ["display", "row1", "row2", "row3", "row4"]}]}}`,
            `{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "row5", "component": "Row", "children": ["btnClear"]}, {"id": "btnClear", "component": "Button", "children": ["textClear"], "action": {"event": {"name": "buttonClick", "context": {"value": "C"}}}}, {"id": "textClear", "component": "Text", "text": "C"}]}}`,
            `{"version": "v0.9", "updateComponents": {"surfaceId": "calculator", "components": [{"id": "root", "component": "Column", "children": ["display", "row1", "row2", "row3", "row4", "row5"]}]}}`
        ]

        this.enqueueCommands(lines)
        console.log(`[Calculator] enqueued ${this.getQueueLength()} initial commands`)
    }

    protected processAction(action: ServerAction): void {
        console.log(`[Calculator] processAction: ${action.name}`)

        if (action.name === "buttonClick") {
            const valueContext = action.context.get("value")
            if (valueContext !== undefined && valueContext instanceof string) {
                this.processButtonClick(valueContext)
            } else if (valueContext instanceof DataBinding) {
                // DataBinding - can't resolve here, ignore
                throw new Error(`[Calculator] value is DataBinding, ignoring`)
            } else if (valueContext instanceof number) {
                // @SuppressWarnings("redundant-non-null-assertion")
                this.processButtonClick(valueContext!.toString())
            } else {
                console.log(`[Calculator] unknown value type: ${typeof valueContext}`)
            }
        }
    }

    private addSymbol(value: string) {
        if (this.displayValue == "0")
            this.displayValue = value
        else
            this.displayValue += value
        this.currentValue += value
    }

    private processButtonClick(value: string): void {
        console.log(`[Calculator] processing button click: ${value}`)

        if (value >= "0" && value <= "9" || value === ".") {
            // Decimal point or dot.
            this.addSymbol(value)
        } else if (value === "C") {
            // Clear
            this.displayValue = "0"
            this.currentValue = "0"
            this.pendingOperation = ""
            this.leftOperand = 0
        } else if (value === "=") {
            // Equals - perform pending operation
            // @SuppressWarnings("implicit-truthiness")
            if (this.pendingOperation && this.pendingOperation !== "=") {
                const rightOperand = parseFloat(this.currentValue)
                let result: number = 0
                console.log(`LEFT ${this.leftOperand} OP ${this.pendingOperation} RIGHT ${rightOperand}`)
                switch (this.pendingOperation) {
                    case "+": result = this.leftOperand + rightOperand; break
                    case "-": result = this.leftOperand - rightOperand; break
                    case "*": result = this.leftOperand * rightOperand; break
                    case "/": result = this.leftOperand / rightOperand; break
                }
                this.displayValue = result.toString()
                this.currentValue = "0"
                this.pendingOperation = "="
            }
        } else if (value === "+" || value === "-" || value === "*" || value === "/") {
            // Operation
            this.leftOperand = parseFloat(this.currentValue)
            this.pendingOperation = value
            this.displayValue += value
            this.currentValue = ""
        }
        // Enqueue display update using helper
        this.enqueueDisplayUpdate("/display", this.displayValue)
    }
}

/** Remote calculator that connects to SMARTY WebSocket server */
class RemoteCalculatorStream extends StreamedApp {
    private stream: SmartyInteractiveStream
    private connectionPromise: Promise<void>
    private incomingCount: int = 0
    private outgoingCount: int = 0

    constructor(httpClient: HttpClient) {
        super("calculator", "fooBar", "A2UI")
        console.log("[RemoteCalculatorStream] initializing")
        this.stream = new SmartyInteractiveStream("ws://localhost:4000/smarty/ws/calculator", httpClient)
        const llmConfig: LLMConfig = {
            endpoint: "https://api.deepseek.com/v1",
            key: "mock-key",
            model: "deepseek-v4-flash",
            parameters: { temperature: 0.7 }
        }
        // Calculator plugin sends UI on init - no query needed
        this.connectionPromise = this.stream.connect(llmConfig, {
            stream: true,
            respond: ResponseMode.A2UI
        })
        this.connectionPromise.catch(err => console.error("[RemoteCalculatorStream] Connection error:", err))
    }

    protected enqueueInitialCommands(): void {
        // No initial commands - UI will come from SMARTY server
    }

    protected processAction(action: ServerAction): void {
        // Forward actions to SMARTY server
        this.outgoingCount++
        console.log(`[RemoteCalculatorStream] OUT #${this.outgoingCount} ${new Date().toISOString()} action: ${action.name}`)
        if (action.context.size > 0) {
            console.log(`[RemoteCalculatorStream]   context size: ${action.context.size}`)
            //for (const [key, value] of action.context) {
            //    console.log(`[RemoteCalculatorStream]     ${key}: ${typeof value}`)
            //}
        }
        this.stream.write(action.toJson()).catch(err => console.error("[RemoteCalculatorStream] Failed to send action:", err))
    }

    async read(): Promise<jsonx.JsonElement | undefined> {
        try {
            // Wait for connection to be established first
            await this.connectionPromise
            const element = await this.stream.read()
            if (element !== undefined) {
                this.incomingCount++
                console.log(`[RemoteCalculatorStream] IN #${this.incomingCount} ${new Date().toISOString()} type: ${element.jsonType}`)
                // Log more details for certain types
                if (element.jsonType === jsonx.JsonType.JsonObject) {
                    const typeElem = element.tryGetElement('type')
                    if (typeElem !== undefined && typeElem.jsonType === jsonx.JsonType.JsonString) {
                        console.log(`[RemoteCalculatorStream]   message type: ${typeElem.asString()}`)
                    }
                }
            } else {
                console.log(`[RemoteCalculatorStream] IN EOF`)
            }
            return element
        } catch (error) {
            console.error(`[RemoteCalculatorStream] Error in read: ${error}`)
            // Return undefined to signal end of stream on error
            return undefined
        }
    }

    override dispose(): void {
        console.log(`[RemoteCalculatorStream] traffic summary: ${this.incomingCount} incoming, ${this.outgoingCount} outgoing`)
        this.stream.close()
        super.dispose()
    }
}

@memo
function DemoCard(
    text: string,
    @memo content: () => void
) {
    Container({
        minHeight: 500,
        minWidth: 300,
        //sizePolicy: SizePolicy.Stretched
    }) {
        provideMockDynamicValueResolver(() => {
            Card({}) {
                ArkUI3Text(text, { fontSize: 18, padding: indents(0, 0, 16, 0) })
                Divider({ axis: DividerAxis.Horizontal })
                content()
            }
        })
    }
}

@memo
function RemoteCalculatorSurface(remoteStream: RemoteCalculatorStream) {
    console.log("[RemoteCalculatorSurface] rendering")
    SurfacesFromReader(remoteStream, remoteStream, false)
}

@memo
export function TabA2UI(): void {
    const ctx = AmbientContext()
    const remoteStream = rememberDisposable(() => {
        console.log("[TabA2UI] creating new RemoteCalculatorStream")
        return new RemoteCalculatorStream(ctx.getHttpClient())
    }, (stream?: RemoteCalculatorStream) => {
        console.log("[TabA2UI] disposing RemoteCalculatorStream")
        stream?.dispose()
    })

    Column({ contentGap: 10, padding: indents(10) }) {
        Title("calculator")
    Row({sizePolicy: SizePolicy.Stretched}) {
       withTheme(A2UIThemeLight) {
            /*DemoCard("Local Calculator") {
                const calculator = remember(() => new Calculator())
                SurfacesFromReader(calculator, calculator)
            }*/
            DemoCard(tr("remoteCalculatorSmarty")) {
                RemoteCalculatorSurface(remoteStream)
            }
        }
    }
    }
}
