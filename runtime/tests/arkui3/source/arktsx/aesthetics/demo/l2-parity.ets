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
 * In-framework L2 parity check: run the guideline ensemble (and optionally the
 * YOLOv8 UI detector) over a newline-separated list of PNG files and print
 * one JSON line per image:
 *
 *   {"file":"...","vendors":{"Apple":0.61,...},"ensemble":0.63,"yolo":[{"c":17,"x1":...}]}
 *
 * Compare against parity/reference/resnet50.npz (keras ground truth) with
 * tools/check_inframework.py. Weights:
 *
 *   AESTHETICS_L2_DIR=models/        dir with {Apple..Samsung}.{param,bin}
 *   AESTHETICS_YOLO_PARAM / AESTHETICS_YOLO_BIN   optional YOLOv8 pass
 *   AESTHETICS_PARITY_LIST=/path/to/files.txt     PNG list (one per line)
 */

import { Process, readFileBinarySync, readFileSync, writeFileSync } from "arktsx.io"
import { Libc } from "arktsx.libc"
import {
    GuidelineEnsemble,
    PixelFrame,
    Yolov8UiDetector,
    pixelFrameFromPng,
    rgbaToPlanarRgbNearestCenter,
    uiClassName
} from "arktsx.aesthetics"
import { Base64, DirectBuffer } from "arktsx.io"

function main(): void {    Libc.initCrashHandlers()
    const env = Process.current()
    const listPath = env.getEnv("AESTHETICS_PARITY_LIST")
    const l2Dir = env.getEnv("AESTHETICS_L2_DIR")
    const yoloParam = env.getEnv("AESTHETICS_YOLO_PARAM")
    const yoloBin = env.getEnv("AESTHETICS_YOLO_BIN")
    if (listPath.length === 0 || l2Dir.length === 0) {
        console.log("[l2-parity] set AESTHETICS_PARITY_LIST and AESTHETICS_L2_DIR")
        new StdProcess.ProcessManager().exit(1)
    }

    const ensemble = new GuidelineEnsemble(l2Dir)
    if (!ensemble.load()) {
        console.log(`[l2-parity] failed to load ensemble from ${l2Dir}`)
        new StdProcess.ProcessManager().exit(1)
    }
    console.log(`[l2-parity] ensemble vendors: ${ensemble.vendorNames()}`)

    let detector: Yolov8UiDetector | undefined = undefined
    if (yoloParam.length > 0 && yoloBin.length > 0) {
        detector = new Yolov8UiDetector()
        if (!detector.load(yoloParam, yoloBin)) {
            console.log("[l2-parity] YOLOv8 weights failed to load — skipping detector pass")
            detector.close()
            detector = undefined
        }
    }

    const listing = readFileSync(listPath)
    const lines = listing.split("\n")
    let debugDumped = false
    const debugDump = env.getEnv("AESTHETICS_PARITY_DUMP")
    for (let i: int = 0; i < lines.length; i++) {
        const file = lines[i].trim()
        if (file.length === 0) continue
        const png = readFileBinarySync(file)
        const frame = pixelFrameFromPng(png)
        png.close()
        if (frame === undefined) {
            console.log(`{"file":"${file}","error":"undecodable"}`)
            continue
        }
        if (!debugDumped && debugDump.length > 0) {
            debugDumped = true
            const resized = new DirectBuffer(224 * 224 * 4)
            const planar = new DirectBuffer(224 * 224 * 3 * 4)
            // replicate the ensemble's preprocessing for the dump
            dumpPreprocess(frame, resized, planar)
            writeFileSync(debugDump, Base64.encodeBuffer(planar))
            writeFileSync(`${debugDump}.rgba`, Base64.encodeBuffer(resized))
            writeFileSync(`${debugDump}.orig`, Base64.encodeBuffer(frame.rgba))
            console.log(`[l2-parity] dumped planar+rgba+orig b64 to ${debugDump}*)`)
            resized.close()
            planar.close()
        }
        const scores = ensemble.score(frame)
        if (scores === undefined) {
            console.log(`{"file":"${file}","error":"score failed"}`)
            frame.rgba.close()
            continue
        }
        // dual-path check: score the SAME planar built by dumpPreprocess via
        // scorePlanar — exposes preprocessing vs inference divergence
        let planarScore = ""
        if (debugDump.length > 0) {
            const planar = new DirectBuffer(224 * 224 * 3 * 4)
            const resized = new DirectBuffer(224 * 224 * 4)
            dumpPreprocess(frame, resized, planar)
            const ps = ensemble.scorePlanar(planar)
            if (ps !== undefined) {
                planarScore = `,"scorePlanar_apple":${ps.perVendor.get("Apple")!.toFixed(6)}`
            }
            resized.close()
            planar.close()
        }
        let json = `{"file":"${file}","ensemble":${scores.ensemble.toFixed(6)},"vendors":{`
        const names = ensemble.vendorNames()
        for (let v: int = 0; v < names.length; v++) {
            const p = scores.perVendor.get(names[v])
            if (p !== undefined && p >= 0.0) {
                json += `${v > 0 ? "," : ""}"${names[v]}":${p.toFixed(6)}`
            }
        }
        json += "}"
        json += planarScore
        if (detector !== undefined) {
            const found = detector.detect(frame)
            json += `,"yolo_n":${found.length},"yolo":[`
            for (let e: int = 0; e < found.length; e++) {
                const el = found[e]
                json += `${e > 0 ? "," : ""}{"cls":"${uiClassName(el.classId)}","conf":${el.confidence.toFixed(4)}`
                json += `,"x1":${el.x1.toFixed(1)},"y1":${el.y1.toFixed(1)},"x2":${el.x2.toFixed(1)},"y2":${el.y2.toFixed(1)}}`
            }
            json += "]"
        }
        json += "}"
        console.log(json)
        frame.rgba.close()
    }
    ensemble.close()
    if (detector !== undefined) detector.close()
    new StdProcess.ProcessManager().exit(0)
}

main()

/** Replicates the ensemble preprocessing via the lib's exported converter. */
function dumpPreprocess(frame: PixelFrame, resized: DirectBuffer, planar: DirectBuffer): void {
    rgbaToPlanarRgbNearestCenter(frame, planar, 224)
}
