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
 * Aesthetics-layer convergence over a corpus of real screens: for every case
 * (a rendered PNG + its hierarchy-dump JSON), run each measurement layer
 * independently — L0 tree walk, L1 pixels, L2 local neural prior, L3 vision
 * judge — and report how well they agree (rank correlation of composites plus
 * per-axis agreement).
 *
 *   AESTHETICS_CORPUS=dir    corpus dir (default ../preso/test/golden)
 *   AESTHETICS_DEMO_PROFILE  us|eu|cn|jp
 *   AESTHETICS_VISION_* / LITELLM_API_KEY / GLM_API_KEY  enable L3
 *   AESTHETICS_L2_{PARAM,BIN}  enable L2 (once weights are vendored)
 */

import { Dir, Libc } from "arktsx.libc"
import { Base64, DirectBuffer, Process, ensureDirSync, existsSync, readFileBinarySync, readFileSync, writeFileSync } from "arktsx.io"
import { HttpClient } from "arktsx.http-client"
import { ColorAlphaType, ColorType, EncodedImageFormat, Image } from "arktsx.graphics"
import { ImageInfoExt } from "arktsx.graphics/extensions"
import {
    AestheticProfileId,
    CaseLayerVectors,
    GeometryAssessment,
    JudgedScreen,
    LocalAestheticScorer,
    PixelAssessment,
    PixelFrame,
    VisionJudge,
    assessBoxes,
    assessPixels,
    allAxes,
    axisName,
    convergenceMatrix,
    convergenceToJSON,
    dumpToBoxes,
    getAestheticProfile,
    parseAestheticProfile,
    pixelFrameFromPng,
    visionJudgeConfigFromEnv,
    weightedComposite
} from "arktsx.aesthetics"

const DEFAULT_STEPS: double[] = [4, 8, 12, 16, 24, 32]
const S_IFMT: int = 0o170000
const S_IFDIR: int = 0o40000

/** One rendered case: a PNG screenshot and its hierarchy dump. */
export class CaseFiles {
    readonly id: string
    readonly pngPath: string
    readonly jsonPath: string

    constructor(id: string, pngPath: string, jsonPath: string) {
        this.id = id
        this.pngPath = pngPath
        this.jsonPath = jsonPath
    }
}

function env(name: string): string {
    const value = Process.current().getEnv(name)
    return value.length > 0 ? value.trim() : ""
}

function isDirectory(path: string): boolean {
    const st = Dir.lstat(path)
    if (st.ino === 0) return false
    return (st.mode & S_IFMT) === S_IFDIR
}

function joinPath(dir: string, name: string): string {
    if (dir.length === 0) return name
    if (dir.charCodeAt(dir.length - 1) === 47) return dir + name
    return dir + "/" + name
}

function endsWithPng(name: string): boolean {
    const n = name.length
    return n >= 4 && name.substring(n - 4) === ".png"
}

/** Recursively collect every `.png` under `dir` (sorted). */
function walkPngFiles(dir: string, out: string[]): void {
    let d: Dir
    try {
        d = Dir.opendir(dir)
    } catch (unreadableDir) {
        // opendir throws on a missing or permission-denied dir — nothing to walk
        return
    }
    while (true) {
        let name: string
        try {
            name = d.readdir()
        } catch (endOfDirectory) {
            // readdir signals exhaustion by throwing — the walk is done
            break
        }
        if (name.length === 0) break
        if (name === "." || name === "..") continue
        const full = joinPath(dir, name)
        if (isDirectory(full)) {
            walkPngFiles(full, out)
        } else if (endsWithPng(name)) {
            out.push(full)
        }
    }
    try {
        d.closedir()
    } catch (alreadyClosed) {
        // a failed readdir can leave the handle closed — nothing to release
    }
}

/** Enumerate PNG + sibling-JSON cases; a PNG without a `.json` sibling is skipped. */
export function collectCases(corpusDir: string): CaseFiles[] {
    const pngs: string[] = []
    walkPngFiles(corpusDir, pngs)
    pngs.sort()
    const cases: CaseFiles[] = []
    for (let i = 0; i < pngs.length; i++) {
        const png = pngs[i]
        const json = png.substring(0, png.length - 4) + ".json"
        if (!existsSync(json)) continue
        const id = png.substring(0, png.length - 4)
        cases.push(new CaseFiles(id, png, json))
    }
    return cases
}

/** Encode a frame to JPEG base64 for the L3 payload. */
function jpegBase64(frame: PixelFrame): string {
    const info = ImageInfoExt.make(frame.width, frame.height, ColorType.RGBA_8888, ColorAlphaType.UNPREMUL)
    const image = Image.makeRaster(info, frame.rgba.asArrayBuffer(), frame.width * 4)
    const data = image.encodeToData(EncodedImageFormat.JPEG, 80)
    const wrapper = new DirectBuffer(data!.writableData(), data!.size, data!)
    const base64 = Base64.encodeBuffer(wrapper)
    wrapper.close()
    return base64
}

function fillIfUnassessed(axes: Map<string, double>, name: string, value: double): void {
    if (value < 0.0) return
    const current = axes.get(name)
    if (current === undefined || current < 0.0) {
        axes.set(name, value)
    }
}

/** Merge layer axes with the cascade precedence: L0 authoritative, L1 fills, L3 fills. */
function mergeAxes(
    l0: Map<string, double>,
    l1: Map<string, double>,
    l3: Map<string, double>
): Map<string, double> {
    const axes = new Map<string, double>()
    for (let i = 0; i < allAxes().length; i++) {
        axes.set(axisName(allAxes()[i]), -1.0)
    }
    for (const name of l0.keys()) fillIfUnassessed(axes, name, l0.get(name)!)
    for (const name of l1.keys()) fillIfUnassessed(axes, name, l1.get(name)!)
    for (const name of l3.keys()) fillIfUnassessed(axes, name, l3.get(name)!)
    return axes
}

function geometryAxesOf(l0: GeometryAssessment): Map<string, double> {
    const m = new Map<string, double>()
    m.set("alignment", l0.alignment)
    m.set("spacing", l0.spacing)
    m.set("contrast", l0.contrast)
    m.set("balance", l0.balance)
    m.set("density", l0.density)
    return m
}

function pixelAxesOf(l1: PixelAssessment): Map<string, double> {
    const m = new Map<string, double>()
    m.set("alignment", l1.alignment)
    m.set("density", l1.density)
    m.set("spacing", l1.spacing)
    m.set("color", l1.color)
    return m
}

class CaseResult {
    readonly caseId: string
    readonly merged: Map<string, double>
    readonly composite: double
    readonly coverage: double
    readonly meanSaturation: double
    readonly neuralPrior: double
    readonly layers: Map<string, string>

    constructor(
        caseId: string,
        merged: Map<string, double>,
        composite: double,
        coverage: double,
        meanSaturation: double,
        neuralPrior: double,
        layers: Map<string, string>
    ) {
        this.caseId = caseId
        this.merged = merged
        this.composite = composite
        this.coverage = coverage
        this.meanSaturation = meanSaturation
        this.neuralPrior = neuralPrior
        this.layers = layers
    }
}

function caseResultToJSON(r: CaseResult): jsonx.JsonElement {
    const el = new jsonx.JsonElement()
    el.setElement("caseId", jsonx.JsonElement.createString(r.caseId))
    el.setElement("composite", jsonx.JsonElement.createDouble(r.composite))
    el.setElement("coverage", jsonx.JsonElement.createDouble(r.coverage))
    el.setElement("meanSaturation", jsonx.JsonElement.createDouble(r.meanSaturation))
    el.setElement("neuralPrior", jsonx.JsonElement.createDouble(r.neuralPrior))
    const axes = new jsonx.JsonElement()
    for (let i = 0; i < allAxes().length; i++) {
        const name = axisName(allAxes()[i])
        const value = r.merged.get(name)
        axes.setElement(name, jsonx.JsonElement.createDouble(value === undefined ? -1.0 : value))
    }
    el.setElement("axes", axes)
    const layers = new jsonx.JsonElement()
    for (const key of r.layers.keys()) {
        layers.setElement(key, jsonx.JsonElement.createString(r.layers.get(key)!))
    }
    el.setElement("layers", layers)
    return el
}

export function main(): void {
    Libc.initCrashHandlers()
    waitForCompletion(async () => {
        const corpusDir = env("AESTHETICS_CORPUS").length > 0 ? env("AESTHETICS_CORPUS") : "../preso/test/golden"
        const profileId = env("AESTHETICS_DEMO_PROFILE").length > 0
            ? parseAestheticProfile(env("AESTHETICS_DEMO_PROFILE"))
            : AestheticProfileId.US
        const profile = getAestheticProfile(profileId)

        const cases = collectCases(corpusDir)
        console.log(`[aesthetics-convergence] corpus ${corpusDir}: ${cases.length} cases, profile ${profile.label}`)

        // L2/L3 wiring (both skip cleanly when unconfigured).
        const scorer = LocalAestheticScorer.fromEnv()
        const scorerLoaded = scorer.load()
        const judgeConfig = visionJudgeConfigFromEnv()
        const judge = judgeConfig !== undefined ? new VisionJudge(new HttpClient(), judgeConfig) : undefined
        if (scorerLoaded) console.log(`[aesthetics-convergence] L2 local scorer loaded`)
        if (judge !== undefined) console.log(`[aesthetics-convergence] L3 judge: ${judgeConfig!.model}`)

        const layerVectors: CaseLayerVectors[] = []
        const results: CaseResult[] = []
        for (let i = 0; i < cases.length; i++) {
            const c = cases[i]
            const png = readFileBinarySync(c.pngPath)
            const frame = pixelFrameFromPng(png)
            png.close()
            const jsonText = readFileSync(c.jsonPath)
            if (frame === undefined) {
                console.log(`[aesthetics-convergence] skip ${c.id}: not a decodable PNG`)
                continue
            }
            try {
                const boxes = dumpToBoxes(jsonText)
                let screenW: double = 0.0
                let screenH: double = 0.0
                for (let b = 0; b < boxes.length; b++) {
                    if (!boxes[b].visible) continue
                    if (boxes[b].right() > screenW) screenW = boxes[b].right()
                    if (boxes[b].bottom() > screenH) screenH = boxes[b].bottom()
                }
                if (screenW <= 0.0) screenW = frame.width.toDouble()
                if (screenH <= 0.0) screenH = frame.height.toDouble()

                const layers = new Map<string, string>()
                // L0 tree walk
                let l0Axes = new Map<string, double>()
                if (boxes.length > 0) {
                    const l0 = assessBoxes(boxes, screenW, screenH, DEFAULT_STEPS)
                    l0Axes = geometryAxesOf(l0)
                    layers.set("l0", "ran")
                } else {
                    layers.set("l0", "skipped: no boxes")
                }
                // L1 pixels
                let l1Axes = new Map<string, double>()
                let coverage: double = -1.0
                let meanSaturation: double = -1.0
                try {
                    const l1 = assessPixels(frame, profile, DEFAULT_STEPS)
                    l1Axes = pixelAxesOf(l1)
                    coverage = l1.coverage
                    meanSaturation = l1.meanSaturation
                    layers.set("l1", "ran")
                } catch (e) {
                    layers.set("l1", `failed: ${e instanceof Error ? e.message : "broken frame"}`)
                }
                // L2 local neural prior
                let neuralPrior: double = -1.0
                if (scorerLoaded) {
                    const prior = scorer.score(frame)
                    neuralPrior = prior === undefined ? -1.0 : prior
                    layers.set("l2", prior === undefined ? "failed" : "ran")
                } else {
                    layers.set("l2", "skipped: no weights")
                }
                // L3 vision judge
                let l3Axes = new Map<string, double>()
                if (judge !== undefined) {
                    try {
                        const screen = new JudgedScreen(c.id, jpegBase64(frame), [], "")
                        const verdict = await judge.judge(screen, profile)
                        l3Axes = verdict.axes
                        layers.set("l3", "ran")
                    } catch (e) {
                        layers.set("l3", `failed: ${e instanceof Error ? e.message : "judge error"}`)
                    }
                } else {
                    layers.set("l3", "skipped: no API key")
                }

                const merged = mergeAxes(l0Axes, l1Axes, l3Axes)
                const composite = weightedComposite(merged, profile)
                layerVectors.push(new CaseLayerVectors(c.id, l0Axes, l1Axes, neuralPrior, l3Axes))
                results.push(new CaseResult(c.id, merged, composite, coverage, meanSaturation, neuralPrior, layers))
                console.log(`[aesthetics-convergence] ${c.id}: composite ${composite.toFixed(2)} (l0 ${layers.get("l0")}, l1 ${layers.get("l1")}, l2 ${layers.get("l2")}, l3 ${layers.get("l3")})`)
            } finally {
                frame.rgba.close()
            }
        }

        const matrix = convergenceMatrix(layerVectors, profile)
        console.log("\n[aesthetics-convergence] === layer convergence (rank correlation) ===")
        for (let i = 0; i < matrix.length; i++) {
            const row = matrix[i]
            let line = `${row.layerA} vs ${row.layerB}: composite spearman ${row.compositeSpearman.toFixed(2)}`
            for (let j = 0; j < row.axisAgreement.length; j++) {
                line += `\n    ${row.axisAgreement[j].axis}: spearman ${row.axisAgreement[j].spearman.toFixed(2)}, mean|Δ| ${row.axisAgreement[j].meanAbsDiff.toFixed(2)}`
            }
            console.log(line)
        }

        ensureDirSync("build")
        const report = new jsonx.JsonElement()
        report.setElement("profile", jsonx.JsonElement.createString(profile.label))
        const caseArray: jsonx.JsonElement[] = []
        for (let i = 0; i < results.length; i++) {
            caseArray.push(caseResultToJSON(results[i]))
        }
        report.setElement("cases", jsonx.JsonElement.createArray(caseArray))
        report.setElement("convergence", JSON.parseJsonElement(convergenceToJSON(matrix)))
        writeFileSync("build/convergence.json", JSON.stringifyJsonElement(report))

        if (judge !== undefined) judge.shutdown()
        if (scorerLoaded) scorer.close()
        console.log("\n[aesthetics-convergence] wrote build/convergence.json")
    })
    new StdProcess.ProcessManager().exit(0)
}
