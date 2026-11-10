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

/**
 * Headless aesthetics demo. Without input it judges two synthetic frames —
 * a clean card grid and a jittered, cluttered variant — through the full
 * cascade and prints the machine JSON plus the repair-prompt dialect, so the
 * whole pipeline runs with zero external dependencies (L2/L3 skip cleanly).
 *
 *   AESTHETICS_DEMO_INPUT=/path/a.png[,/path/b.png]   judge PNG files instead
 *   AESTHETICS_DEMO_PROFILE=us|eu|cn|jp               aesthetic profile
 *
 * With a vision API key in the environment (see visionJudgeConfigFromEnv)
 * the pair also goes through the L3 pairwise compare.
 */

import { DirectBuffer, Process, ensureDirSync, readFileBinarySync, writeFileSync } from "arktsx.io"
import { Libc } from "arktsx.libc"
import { HttpClient } from "arktsx.http-client"
import {
    AestheticProfileId,
    AestheticsCascade,
    CascadeConfig,
    CascadeInput,
    PixelFrame,
    getAestheticProfile,
    jpegBase64OfFrame,
    judgementToJSON,
    parseAestheticProfile,
    pixelFrameFromPng,
    repairPrompt
} from "arktsx.aesthetics"

const WIDTH: int = 240
const HEIGHT: int = 400

/** A clean 3-card grid + banner, all edges shared and on-step. */
function cleanFrame(): PixelFrame {
    return paintedFrame((setPixel) => {
        for (let c: int = 0; c < 3; c++) {
            card(setPixel, 16 + c * 70, 40, 56, 120)
        }
        card(setPixel, 16, 200, 196, 100)
    })
}

/** Same content, jittered positions and one oversized dead band. */
function clutteredFrame(): PixelFrame {
    return paintedFrame((setPixel) => {
        card(setPixel, 14, 38, 56, 120)
        card(setPixel, 89, 45, 56, 118)
        card(setPixel, 157, 33, 58, 122)
        card(setPixel, 21, 203, 190, 96)
    })
}

/**
 * A filled card. Deliberately un-stroked: a dark border would dominate the
 * Otsu split and the light surface would binarize into the background — the
 * fill alone gives both realistic ink coverage and profile edges.
 */
function card(
    setPixel: (x: int, y: int, r: int, g: int, b: int) => void,
    x: int,
    y: int,
    w: int,
    h: int
): void {
    for (let j: int = y; j < y + h; j++) {
        for (let i: int = x; i < x + w; i++) {
            setPixel(i, j, 208, 208, 218)
        }
    }
}

function paintedFrame(paint: (setPixel: (x: int, y: int, r: int, g: int, b: int) => void) => void): PixelFrame {
    const buffer = new DirectBuffer(WIDTH * HEIGHT * 4)
    for (let i: int = 0; i < WIDTH * HEIGHT; i++) {
        buffer.writeInt8(i * 4, 255)
        buffer.writeInt8(i * 4 + 1, 255)
        buffer.writeInt8(i * 4 + 2, 255)
        buffer.writeInt8(i * 4 + 3, 255)
    }
    const setPixel = (x: int, y: int, r: int, g: int, b: int): void => {
        if (x < 0 || x >= WIDTH || y < 0 || y >= HEIGHT) return
        const i = (y * WIDTH + x) * 4
        buffer.writeInt8(i, r.toByte())
        buffer.writeInt8(i + 1, g.toByte())
        buffer.writeInt8(i + 2, b.toByte())
    }
    paint(setPixel)
    return new PixelFrame(buffer, WIDTH, HEIGHT)
}

function strokeRect(
    setPixel: (x: int, y: int, r: int, g: int, b: int) => void,
    x: int,
    y: int,
    w: int,
    h: int
): void {
    for (let i: int = x; i < x + w; i++) {
        setPixel(i, y, 0, 0, 0)
        setPixel(i, y + h - 1, 0, 0, 0)
    }
    for (let j: int = y; j < y + h; j++) {
        setPixel(x, j, 0, 0, 0)
        setPixel(x + w - 1, j, 0, 0, 0)
    }
}

function inputFor(screenId: string, frame: PixelFrame, intent: string): CascadeInput {
    const input = new CascadeInput(screenId)
    input.frame = frame
    input.jpegBase64 = jpegBase64OfFrame(frame)
    input.intent = intent
    input.screenW = frame.width.toDouble()
    input.screenH = frame.height.toDouble()
    return input
}

function saveReport(screenId: string, text: string): void {
    ensureDirSync("build")
    writeFileSync(`build/aesthetics-demo-${screenId}.json`, text)
}

export function main(): void {
    Libc.initCrashHandlers()
    waitForCompletion(async () => {
        const env = Process.current()
        let profileId = AestheticProfileId.US
        const profileText = env.getEnv("AESTHETICS_DEMO_PROFILE")
        if (profileText.length > 0) {
            profileId = parseAestheticProfile(profileText)
        }
        const profile = getAestheticProfile(profileId)
        console.log(`[aesthetics-demo] profile: ${profile.label}`)

        const config = new CascadeConfig()
        config.profile = profileId
        config.l2ParamPath = env.getEnv("AESTHETICS_L2_PARAM")
        config.l2BinPath = env.getEnv("AESTHETICS_L2_BIN")
        const cascade = new AestheticsCascade(new HttpClient(), config)

        const inputSpec = env.getEnv("AESTHETICS_DEMO_INPUT")
        let inputA: CascadeInput
        let inputB: CascadeInput | undefined = undefined
        if (inputSpec.length > 0) {
            const paths = inputSpec.split(",")
            const pngA = readFileBinarySync(paths[0].trim())
            const frameA = pixelFrameFromPng(pngA)
            if (frameA === undefined) {
                console.log(`[aesthetics-demo] ${paths[0]} is not a decodable PNG`)
                new StdProcess.ProcessManager().exit(1)
                return
            }
            inputA = inputFor("file-a", frameA, env.getEnv("AESTHETICS_DEMO_INTENT"))
            if (paths.length > 1) {
                const pngB = readFileBinarySync(paths[1].trim())
                const frameB = pixelFrameFromPng(pngB)
                if (frameB !== undefined) {
                    inputB = inputFor("file-b", frameB, inputA.intent)
                }
            }
        } else {
            inputA = inputFor("clean", cleanFrame(), "a three-card grid with a banner")
            inputB = inputFor("cluttered", clutteredFrame(), "a three-card grid with a banner")
        }

        const reportA = await cascade.assess(inputA)
        console.log(`\n[aesthetics-demo] === ${inputA.screenId} ===`)
        console.log(judgementToJSON(reportA))
        console.log(repairPrompt(reportA))
        saveReport(inputA.screenId, judgementToJSON(reportA))

        if (inputB !== undefined) {
            const reportB = await cascade.assess(inputB)
            console.log(`\n[aesthetics-demo] === ${inputB.screenId} ===`)
            console.log(judgementToJSON(reportB))
            saveReport(inputB.screenId, judgementToJSON(reportB))

            const pairwise = await cascade.compare(inputA, inputB)
            console.log(`\n[aesthetics-demo] pairwise: winner=${pairwise.winner} — ${pairwise.reason}`)
        }

        inputA.frame!.rgba.close()
        if (inputB !== undefined) {
            inputB.frame!.rgba.close()
        }
        cascade.dispose()
        console.log("\n[aesthetics-demo] done")
    })
    new StdProcess.ProcessManager().exit(0)
}
