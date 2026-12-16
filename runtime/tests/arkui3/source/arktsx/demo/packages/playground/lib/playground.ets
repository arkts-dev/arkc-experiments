import { memo } from 'arkui.incremental.runtime.annotations'
import {
    Column, Text, Button, RunApplication,
    Alignment, Color, indents, getStfProxyEnv
} from "arktsx.ui"
import { PointerEvent } from "arktsx.graphics"
import { rememberMutableState } from "arkui.incremental.runtime"
import { Libc } from "arktsx.libc"
import { Process } from "arktsx.io"

@memo
function HelloWorld() {
    const message = "Hello, World!"
    const count = rememberMutableState(0)

    Column({
        contentGap: 20,
        color: Color.White,
        padding: indents(10, 40)
    }) {
        Column({
            contentAlignment: Alignment.Center,
            color: Color.White
          }) {
            Text(message, {
                fontSize: 72,
                color: Color.gray(60)
            })
        }
        Text(`Clicked ${count.value} times`, {
            fontSize: 28,
            color: Color.gray(80)
        })
        Button({
            width: 400,
            height: 80,
            padding: indents(100, 20),
            onClick: (event: PointerEvent) => {
                count.value += 1
            }
        }, () => {
            Text("Click Me", { fontSize: 36 })
        })
    }
}

export function main(): void {
    Libc.initCrashHandlers()
    RunApplication(@memo()() => HelloWorld(), {
        appTitle: "ArkUI3 Playground",
        frameWidth: 600,
        frameHeight: 1300,
        enableDebug: true,
        stfUrl: getStfProxyEnv(),
        headless: true,
        onDeinitApp: () => {
            Libc.exit(0)
        }
    })
}
