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
 * Headless one-shot evaluation runner — the machine interface external
 * orchestrators (e.g. the Rust aesthetic proxy) spawn:
 *
 *   AESTHETICS_EVAL_REQUEST=/path/request.json    (required)
 *
 * Request JSON:  { screenId, pngPath?, dumpPath?, profile?, intent?,
 *                  runL0?, runL1?, runL2?, runL3? }
 * Response:      one judgementToJSON line on stdout, prefixed
 *                "[aesthetics-eval] judgement " for robust framing;
 *                exit code 1 with an error line on invalid input.
 *
 * Layer wiring follows the package defaults: L2 needs
 * AESTHETICS_L2_{PARAM,BIN}, L3 needs AESTHETICS_VISION_* / API keys —
 * both skip cleanly when unconfigured (see cascade.ets).
 */

import { Base64, DirectBuffer, Process, readFileBinarySync, readFileSync } from "arktsx.io"
import { Libc } from "arktsx.libc"
import { HttpClient } from "arktsx.http-client"
import { Image } from "arktsx.graphics"
import { ColorAlphaType, ColorType, EncodedImageFormat } from "arktsx.graphics"
import { ImageInfoExt } from "arktsx.graphics/extensions"
import {
    AestheticProfileId,
    AestheticsCascade,
    CascadeConfig,
    CascadeInput,
    MeasuredBox,
    PixelFrame,
    getAestheticProfile,
    judgementToJSON,
    parseAestheticProfile,
    pixelFrameFromPng,
    dumpToBoxes,
    boxesFromReportJSON
} from "arktsx.aesthetics"

/** Encode a frame to JPEG base64 for the L3 payload (demo.ets pattern). */
function jpegBase64(frame: PixelFrame): string {
    const info = ImageInfoExt.make(frame.width, frame.height, ColorType.RGBA_8888, ColorAlphaType.UNPREMUL)
    const image = Image.makeRaster(info, frame.rgba.asArrayBuffer(), frame.width * 4)
    const data = image.encodeToData(EncodedImageFormat.JPEG, 80)
    const wrapper = new DirectBuffer(data!.writableData(), data!.size, data!)
    const base64 = Base64.encodeBuffer(wrapper)
    wrapper.close()
    return base64
}

function fail(message: string): void {
    console.log(`[aesthetics-eval] error ${message}`)
    new StdProcess.ProcessManager().exit(1)
}

function optionalBool(root: jsonx.JsonElement, key: string, fallback: boolean): boolean {
    const v = root.tryGetElement(key)
    if (v === undefined) return fallback
    // jsonx has JsonTrue/JsonFalse (no JsonBool); anything else keeps the default.
    if (v.jsonType === jsonx.JsonType.JsonTrue) return true
    if (v.jsonType === jsonx.JsonType.JsonFalse) return false
    return fallback
}

function optionalString(root: jsonx.JsonElement, key: string): string {
    const v = root.tryGetElement(key)
    if (v === undefined) return ""
    if (v.jsonType !== jsonx.JsonType.JsonString) return ""
    return v.asString()
}

export function main(): void {
    Libc.initCrashHandlers()
    waitForCompletion(async (): Promise<void> => {
        const env = Process.current()
        const requestPath = env.getEnv("AESTHETICS_EVAL_REQUEST")
        if (requestPath.length === 0) {
            fail("AESTHETICS_EVAL_REQUEST is not set")
            return
        }
        let requestText: string
        try {
            requestText = readFileSync(requestPath)
        } catch (unreadable) {
            fail(`cannot read request: ${requestPath}`)
            return
        }
        let root: jsonx.JsonElement
        try {
            root = JSON.parseJsonElement(requestText)
        } catch (unparsable) {
            fail("request is not valid JSON")
            return
        }
        if (root.jsonType !== jsonx.JsonType.JsonObject) {
            fail("request is not a JSON object")
            return
        }

        const screenId = optionalString(root, "screenId")
        const pngPath = optionalString(root, "pngPath")
        const dumpPath = optionalString(root, "dumpPath")
        const intent = optionalString(root, "intent")

        let profileId = AestheticProfileId.US
        const profileText = optionalString(root, "profile")
        if (profileText.length > 0) {
            try {
                profileId = parseAestheticProfile(profileText)
            } catch (unknownProfile) {
                fail(`unknown profile: ${profileText}`)
                return
            }
        }
        const profile = getAestheticProfile(profileId)
        console.log(`[aesthetics-eval] screen ${screenId.length > 0 ? screenId : "unnamed"}, profile ${profile.label}`)

        // Frame: L1/L2 pixels + L3 jpeg payload. Two paths:
        //  - pngPath: decode via Codec (skia/graphics module) — the usual path
        //  - rgbaPath: caller-provided raw RGBA (little-endian width/height
        //    u32 prefix) — no graphics dependency; used by the SFX on hosts
        //    without an arm64 skia build (models still run!).
        let frame: PixelFrame | undefined = undefined
        const rgbaPath = optionalString(root, "rgbaPath")
        if (rgbaPath.length > 0) {
            const raw = readFileBinarySync(rgbaPath)
            const w: int = raw.readInt32(0)
            const h: int = raw.readInt32(4)
            if (w > 0 && h > 0 && raw.length() >= 8 + w * h * 4) {
                const pixels = new DirectBuffer(w * h * 4)
                for (let i: int = 0; i < w * h * 4; i++) {
                    pixels.writeInt8(i, raw.readInt8(8 + i))
                }
                frame = new PixelFrame(pixels, w, h)
                console.log(`[aesthetics-eval] rgba frame ${w}x${h}`)
            } else {
                fail(`bad rgba frame file: ${rgbaPath}`)
                return
            }
        } else if (pngPath.length > 0) {
            const png = readFileBinarySync(pngPath)
            frame = pixelFrameFromPng(png)
            if (frame === undefined) {
                fail(`${pngPath} is not a decodable PNG`)
                return
            }
        }

        // Boxes: L0 tree geometry from a hierarchy dump (dump.ets), or the
        // compact boxes array carried by the renderer's aesthetics.report
        // (report.ets serialization — the deep-assessment page path).
        let boxes: MeasuredBox[] | undefined = undefined
        if (dumpPath.length > 0) {
            let dumpText: string
            try {
                dumpText = readFileSync(dumpPath)
            } catch (unreadableDump) {
                fail(`cannot read dump: ${dumpPath}`)
                return
            }
            boxes = dumpToBoxes(dumpText)
            console.log(`[aesthetics-eval] dump ${dumpPath}: ${boxes.length} boxes`)
        } else {
            const boxesPath = optionalString(root, "boxesPath")
            if (boxesPath.length > 0) {
                let boxesText: string
                try {
                    boxesText = readFileSync(boxesPath)
                } catch (unreadableBoxes) {
                    fail(`cannot read boxes: ${boxesPath}`)
                    return
                }
                boxes = boxesFromReportJSON(boxesText)
                console.log(`[aesthetics-eval] boxes ${boxesPath}: ${boxes.length} boxes`)
            }
        }

        if (frame === undefined && boxes === undefined) {
            fail("request has neither pngPath nor dumpPath — nothing to assess")
            return
        }

        const input = new CascadeInput(screenId.length > 0 ? screenId : "screen")
        input.boxes = boxes
        input.intent = intent
        if (frame !== undefined) {
            input.frame = frame
            // L3-only payload: encoding the JPEG touches the graphics module
            // (skia). Skip when L3 is off, and tolerate its absence when on
            // (graphics-free hosts like the arm64 SFX: L3 downgrades to
            // "no jpeg payload" instead of failing the whole evaluation).
            if (optionalBool(root, "runL3", true)) {
                try {
                    input.jpegBase64 = jpegBase64(frame)
                } catch (noGraphics) {
                    console.log("[aesthetics-eval] jpeg encode unavailable — L3 payload skipped")
                }
            }
            input.screenW = frame.width.toDouble()
            input.screenH = frame.height.toDouble()
        }

        const config = new CascadeConfig()
        config.profile = profileId
        config.runL0 = optionalBool(root, "runL0", true)
        config.runL1 = optionalBool(root, "runL1", true)
        config.runL2 = optionalBool(root, "runL2", true)
        config.runL3 = optionalBool(root, "runL3", true)
        // L2 resolution mirrors the grasp server: ensemble dir wins over the
        // single-model pair (which in turn wins over the NIMA default).
        const layerEnv = Process.current()
        config.l2EnsembleDir = layerEnv.getEnv("AESTHETICS_L2_DIR")
        config.l2ParamPath = layerEnv.getEnv("AESTHETICS_L2_PARAM")
        config.l2BinPath = layerEnv.getEnv("AESTHETICS_L2_BIN")
        config.yoloParamPath = layerEnv.getEnv("AESTHETICS_YOLO_PARAM")
        config.yoloBinPath = layerEnv.getEnv("AESTHETICS_YOLO_BIN")

        const cascade = new AestheticsCascade(new HttpClient(), config)
        try {
            const report = await cascade.assess(input)
            // One machine-readable line; the leading tag lets callers split
            // diagnostics from the payload robustly.
            console.log(`[aesthetics-eval] judgement ${judgementToJSON(report)}`)
        } catch (assessmentFailure) {
            fail(`assessment failed: ${assessmentFailure.message}`)
            return
        } finally {
            if (frame !== undefined) {
                frame.rgba.close()
            }
            cascade.dispose()
        }
    })
    new StdProcess.ProcessManager().exit(0)
}
