/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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
import { rememberAnimatedState, remember, rememberMutableState, timeAnimation } from 'arkui.incremental.runtime'
import {
    Column, Row, Text, RunApplication, CanvasCore, Container,
    Alignment, Color, ApplicationContext, indents,
    STFAdaptor, STFCommandHandler, ApplicationControl,
    Button, ButtonViewType, TextField, rememberTextFieldState,
    TextAlignment,
    TabController, BasicFlowTabs
} from "arktsx.ui"
import { Libc } from "arktsx.libc"
import { Process } from "arktsx.io"
import { Canvas, Paint, PointerEvent, RoundedRectangle } from "arktsx.graphics"


function hsvToRgb(h: double, s: double, v: double): int {
    const c = v * s
    const x = c * (1.0 - Math.abs((h / 60.0) % 2 - 1.0))
    const m = v - c
    let r: double = 0.0
    let g: double = 0.0
    let b: double = 0.0
    if (h < 60) { r = c; g = x }
    else if (h < 120) { r = x; g = c }
    else if (h < 180) { g = c; b = x }
    else if (h < 240) { g = x; b = c }
    else if (h < 300) { r = x; b = c }
    else { r = c; b = x }
    const ri = Double.toInt((r + m) * 255)
    const gi = Double.toInt((g + m) * 255)
    const bi = Double.toInt((b + m) * 255)
    return (0xFF << 24) | (ri << 16) | (gi << 8) | bi
}

@memo
function StfAnimation() {
    const anim = rememberAnimatedState(() => timeAnimation(time => time), true)
    const circleCount = rememberMutableState<int>(12)
    const nameInput = rememberTextFieldState("")
    const greeting = rememberMutableState<string>("")

    const setCount = (n: int) => {
        if (n < 1) n = 1
        if (n > 100) n = 100
        circleCount.value = n
    }

    const submitName = (_event: PointerEvent) => {
        const name = nameInput.text.trim()
        if (name.length > 0) {
            greeting.value = "Hello, " + name + "!"
        }
    }

    Column({
        contentAlignment: Alignment.Center,
        contentGap: 8
    }) {
        Text("STF Device Mode", {
            fontSize: 20,
            color: Color.White
        })
        Container({ width: 600, height: 340 }) {
            CanvasCore({ backgroundColor: Color.Black }, (canvas: Canvas, rect: RoundedRectangle) => {
                const t = anim.value.toDouble() / 1000.0
                const cx = (rect.right - rect.left) / 2 + rect.left
                const cy = (rect.bottom - rect.top) / 2 + rect.top

                const paint = Paint.make()
                const count = circleCount.value
                const radius = Math.min(cx, cy) * 0.7

                // Rotating ring of circles
                for (let i = 0; i < count; i++) {
                    const angle = Double.toFloat(2.0 * Math.PI * i / count + t * 1.5)
                    const pulse = Double.toFloat(Math.sin(t * 2 + i * 0.5) * 20 + 30)
                    const x = Double.toFloat(cx + radius * Math.cos(angle))
                    const y = Double.toFloat(cy + radius * Math.sin(angle))
                    const hue = ((i * 360 / count + t * 60)).toInt() % 360
                    paint.setColor(hsvToRgb(hue, 0.8, 0.9))
                    canvas.drawCircle(x, y, pulse, paint)
                }

                // Spinning center hexagon
                const sides = 6
                const polyRadius = Double.toFloat(40 + Math.sin(t * 3) * 15)
                paint.setColor(hsvToRgb((t * 90).toInt() % 360, 0.6, 1.0))
                paint.setStrokeWidth(3.0)
                for (let i = 0; i < sides; i++) {
                    const a1 = Double.toFloat(2.0 * Math.PI * i / sides + t * 2.0)
                    const a2 = Double.toFloat(2.0 * Math.PI * ((i + 1) % sides) / sides + t * 2.0)
                    canvas.drawLine(
                        Double.toFloat(cx + polyRadius * Math.cos(a1)),
                        Double.toFloat(cy + polyRadius * Math.sin(a1)),
                        Double.toFloat(cx + polyRadius * Math.cos(a2)),
                        Double.toFloat(cy + polyRadius * Math.sin(a2)),
                        paint
                    )
                }

                paint.close()
            })
        }
        // Circle count display
        Text("" + circleCount.value, {
            fontSize: 24,
            color: Color.Black,
            textAlign: TextAlignment.Center
        })
        // Circle count controls
        Row({
            contentAlignment: Alignment.Center,
            contentGap: 12
        }) {
            Button({
                text: "-",
                buttonView: ButtonViewType.Filled,
                onClick: () => setCount(circleCount.value - 1)
            })
            Button({
                text: "+",
                buttonView: ButtonViewType.Filled,
                onClick: () => setCount(circleCount.value + 1)
            })
        }
        // Name input
        Row({
            contentAlignment: Alignment.Center,
            contentGap: 12
        }) {
            Text("Name:", {
                fontSize: 16,
                color: Color.White
            })
            TextField(nameInput, {
                placeholderText: "Tell me your name",
                width: 200,
                copyable: true,
                pasteable: true
            })
            Button({
                text: "Say Hello",
                buttonView: ButtonViewType.Filled,
                onClick: submitName
            })
        }
        Text(greeting.value.length > 0 ? greeting.value : " ", {
            fontSize: 20,
            color: Color.rgb(0x4C, 0xAF, 0x50)
        })
        Text("frame: " + (anim.value.toDouble() / 33.33).toInt(), {
            fontSize: 14,
            color: Color.Gray
        })
    }
}

@memo
function InteractiveUI() {
    const clickCount = rememberMutableState(0)
    const textInput = rememberTextFieldState("")
    const logText = rememberMutableState<string>("Event log:\n")
    const toggleState = rememberMutableState(false)
    const sliderValue = rememberMutableState(50)

    const appendLog = (msg: string) => {
        logText.value = logText.value + msg + "\n"
    }

    Column({
        contentAlignment: Alignment.Center,
        contentGap: 12,
        padding: indents(16)
    }) {
        Text("Interactive Controls", {
            fontSize: 22,
            color: Color.White
        })

        // Click counter row
        Row({
            contentAlignment: Alignment.Center,
            contentGap: 12
        }) {
            Text("Clicks: " + clickCount.value, {
                fontSize: 16,
                color: Color.White,
                width: 120
            })
            Button({
                text: "Increment",
                buttonView: ButtonViewType.Filled,
                onClick: () => {
                    clickCount.value = clickCount.value + 1
                    appendLog("Click #" + clickCount.value)
                }
            })
            Button({
                text: "Reset",
                buttonView: ButtonViewType.Outlined,
                onClick: () => {
                    clickCount.value = 0
                    appendLog("Counter reset")
                }
            })
        }

        // Text input row
        Row({
            contentAlignment: Alignment.Center,
            contentGap: 12
        }) {
            Text("Input:", {
                fontSize: 16,
                color: Color.White
            })
            TextField(textInput, {
                placeholderText: "Type here...",
                width: 200,
                copyable: true,
                pasteable: true
            })
            Button({
                text: "Submit",
                buttonView: ButtonViewType.Filled,
                onClick: () => {
                    const txt = textInput.text
                    appendLog("Submitted: " + txt)
                    textInput.text = ""
                }
            })
        }

        // Toggle row
        Row({
            contentAlignment: Alignment.Center,
            contentGap: 12
        }) {
            Button({
                text: toggleState.value ? "ON" : "OFF",
                buttonView: toggleState.value ? ButtonViewType.Filled : ButtonViewType.Outlined,
                onClick: () => {
                    toggleState.value = !toggleState.value
                    appendLog("Toggle: " + (toggleState.value ? "ON" : "OFF"))
                }
            })
            Text("Status: " + (toggleState.value ? "Active" : "Inactive"), {
                fontSize: 16,
                color: toggleState.value ? Color.Green : Color.Gray
            })
        }

        // Color buttons row
        Row({
            contentAlignment: Alignment.Center,
            contentGap: 8
        }) {
            Text("Colors:", {
                fontSize: 16,
                color: Color.White
            })
            Button({
                text: "Red",
                buttonView: ButtonViewType.Filled,
                onClick: () => appendLog("Red selected")
            })
            Button({
                text: "Green",
                buttonView: ButtonViewType.Filled,
                onClick: () => appendLog("Green selected")
            })
            Button({
                text: "Blue",
                buttonView: ButtonViewType.Filled,
                onClick: () => appendLog("Blue selected")
            })
        }

        // Echo of current input
        Container({ width: 400, height: 28 }) {
            Text("Echo: " + textInput.text, {
                fontSize: 14,
                color: Color.Yellow
            })
        }

        // Event log
        Container({
            width: 400,
            height: 120,
            padding: indents(8),
            backgroundColor: Color.create(0xFF1a1a2e)
        }) {
            Text(logText.value, {
                fontSize: 12,
                color: Color.Gray
            })
        }
    }
}

@memo
function StfApp() {
    const tabController = remember(() => TabController(
        {
            header: @memo()() => { Text("Animation", { fontSize: 14, color: Color.White }) },
            content: StfAnimation
        },
        {
            header: @memo()() => { Text("Controls", { fontSize: 14, color: Color.White }) },
            content: InteractiveUI
        }
    ))

    Column({
        contentAlignment: Alignment.Center
    }) {
        BasicFlowTabs(tabController)
    }
}

export function main(): void {
    Libc.initCrashHandlers()
    console.log("[STF] main() entered 1")

    const stfUrl = Process.current().getEnv("STF_PROXY")
    console.log("[STF] STF_PROXY=" + stfUrl)
    if (stfUrl.length === 0) {
        console.error("[STF] STF_PROXY environment variable not set")
        console.error("[STF] Usage: STF_PROXY=device-name@host:port npm run run:stf")
        Libc.exit(1)
        return
    }

    RunApplication((app: ApplicationContext) => {
        StfApp()
    }, {
        appTitle: "STF Device",
        frameWidth: 800,
        frameHeight: 600,
        headless: true,
        onInitApp: (app: ApplicationContext) => {
            const control = app.getApplicationControl()
            console.log(`[STF] onInitApp called`)
            const stfHandler: STFCommandHandler = {
                getApplicationControl: () => control,
                getDispatcher: () => app.getDispatcher(),
            }
            console.log("[STF] Starting STF connection to: " + stfUrl)
            app.getDispatcher().setTimeout(() => {
                const stfAdaptor = new STFAdaptor(stfHandler, stfUrl, app.getHttpClient())
                stfAdaptor.connect().then(() => {
                    console.log("[STF] Connected to server")
                }).catch((e: Error) => {
                    console.error("[STF] Connection failed: " + e.message)
                })
            }, 100)
        },
        onDeinitApp: () => {
            Libc.exit(0)
        }
    })
}
