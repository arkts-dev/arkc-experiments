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
 * L2 — SPbU guideline ensemble: five vendor ResNet50 classifiers (ncnn)
 * converted from metrics/aesthetics/guidelines_agents_ResNet50 with
 * batchnorm folded into the conv biases. Each vendor returns one sigmoid
 * probability; the ensemble score is their mean (neuralPrior), per-vendor
 * scores ride along for the judgement detail.
 *
 * Input contract (parity-proven, see parity/ in the aestetic workspace):
 * nearest CENTER-aligned resize to 224x224 RGB, /255, planar float32 CHW —
 * built here from the RGBA PixelFrame in one fused ArkTS pass.
 */

import { DirectBuffer, mapFileSync, Process } from "arktsx.io"
import { InferenceSession } from "arktsx.cv"
import { PixelFrame } from "./pixel-frame"

const MAX_OUTPUT_FLOATS: int = 16
const INPUT_SIZE: int = 224

/** One vendor classifier: name + loaded ncnn session pair. */
class VendorModel {
    readonly vendor: string
    private session: InferenceSession
    private paramBuf: DirectBuffer
    private binBuf: DirectBuffer

    constructor(vendor: string, paramPath: string, binPath: string) {
        this.vendor = vendor
        this.paramBuf = mapFileSync(paramPath)
        this.binBuf = mapFileSync(binPath)
        const session = InferenceSession.create()
        session.setUseGpu(0) // CPU: host servers have no Vulkan; on-device callers may opt back in
        session.setFp16(0)   // fp32 path — parity contract (fp16 drifts + is nondeterministic when packed)
        session.setNumThreads(1)
        if (session.loadParam(this.paramBuf.address(), this.paramBuf.length()) !== 0) {
            session.close()
            throw new Error(`guideline param load failed: ${vendor}`)
        }
        if (session.loadModel(this.binBuf.address(), this.binBuf.length()) !== 0) {
            session.close()
            throw new Error(`guideline weights load failed: ${vendor}`)
        }
        this.session = session
    }

    /** Planar float RGB CHW in `planar` -> vendor probability (graph ends in Sigmoid). */
    run(planar: DirectBuffer, output: DirectBuffer): double {
        if (this.session.setInput(planar.address(), INPUT_SIZE, INPUT_SIZE, 3) !== 0) {
            return -1.0
        }
        const written = this.session.run(output.address(), output.length())
        if (written <= 0) {
            return -1.0
        }
        // the converted graphs end in a Sigmoid layer: out0 is already the
        // probability in 0..1 (the parity probe read the same value directly)
        return output.readFloat32(0).toDouble()
    }

    close(): void {
        this.session.close()
        this.paramBuf.close()
        this.binBuf.close()
    }
}

/** Result of one ensemble scoring pass. */
export class GuidelineScores {
    /** Mean of vendor sigmoids — the cascade neuralPrior. */
    readonly ensemble: double
    /** vendor -> sigmoid probability (-1 for a vendor that failed). */
    readonly perVendor: Map<string, double>
    /** Vendors that actually contributed (ran and produced 0..1). */
    readonly contributed: int

    constructor(ensemble: double, perVendor: Map<string, double>, contributed: int) {
        this.ensemble = ensemble
        this.perVendor = perVendor
        this.contributed = contributed
    }
}

/**
 * The five-vendor guideline ensemble. Construction loads nothing; call
 * load() once (idempotent). A model that fails to load is skipped — the
 * ensemble degrades to the vendors that are available, mirroring how the
 * cascade treats unavailable layers (never fatal).
 */
export class GuidelineEnsemble {
    private models: VendorModel[] = []
    private loaded: boolean = false
    private planar: DirectBuffer | undefined = undefined
    private output: DirectBuffer | undefined = undefined
    private readonly dirPath: string

    /**
     * From AESTHETICS_L2_DIR: a directory holding {Apple,Google,Huawei,
     * Microsoft,Samsung}.{param,bin}. Returns undefined when unset/empty —
     * L2 stays skipped, exactly like the single-model env path.
     */
    static fromEnv(): GuidelineEnsemble | undefined {
        const env = Process.current()
        const dir = env.getEnv("AESTHETICS_L2_DIR")
        if (dir.length === 0) {
            return undefined
        }
        return new GuidelineEnsemble(dir)
    }

    constructor(dirPath: string) {
        this.dirPath = dirPath
    }

    /** Load every vendor found; true when at least one is runnable. */
    load(): boolean {
        if (this.loaded) {
            return this.models.length > 0
        }
        this.loaded = true
        const vendors = ["Apple", "Google", "Huawei", "Microsoft", "Samsung"]
        for (let i = 0; i < vendors.length; i++) {
            const v = vendors[i]
            try {
                const sep = this.dirPath.endsWith("/") ? "" : "/"
                this.models.push(new VendorModel(v, `${this.dirPath}${sep}${v}.param`, `${this.dirPath}${sep}${v}.bin`))
            } catch (unavailable) {
                // vendor weights missing/broken — degrade to the rest
            }
        }
        if (this.models.length === 0) {
            return false
        }
        this.planar = new DirectBuffer(INPUT_SIZE * INPUT_SIZE * 3 * 4)
        this.output = new DirectBuffer(MAX_OUTPUT_FLOATS * 4)
        return true
    }

    isAvailable(): boolean {
        return this.models.length > 0
    }

    vendorNames(): string[] {
        const names: string[] = []
        for (let i = 0; i < this.models.length; i++) {
            names.push(this.models[i].vendor)
        }
        return names
    }

    /**
     * Score a frame. Returns undefined when not loaded or the frame is
     * rejected; never throws on inference failure.
     */
    score(frame: PixelFrame): GuidelineScores | undefined {
        const planar = this.planar
        const output = this.output
        if (planar === undefined || output === undefined || this.models.length === 0) {
            return undefined
        }
        try {
            rgbaToPlanarRgbNearestCenter(frame, planar, INPUT_SIZE)
            const perVendor = new Map<string, double>()
            let sum: double = 0.0
            let contributed: int = 0
            for (let i = 0; i < this.models.length; i++) {
                const p = this.models[i].run(planar, output)
                perVendor.set(this.models[i].vendor, p)
                if (p >= 0.0) {
                    sum += p
                    contributed++
                }
            }
            if (contributed === 0) {
                return undefined
            }
            return new GuidelineScores(sum / contributed.toDouble(), perVendor, contributed)
        } catch (frameRejected) {
            if (frameRejected instanceof Error && frameRejected.message.startsWith("FrameOps")) {
                return undefined
            }
            throw frameRejected
        }
    }

    /**
     * Debug: run the vendors over a caller-built planar tensor (the parity
     * harness verifies the score path in isolation from preprocessing).
     */
    scorePlanar(planar: DirectBuffer): GuidelineScores | undefined {
        const output = this.output
        if (output === undefined || this.models.length === 0) {
            return undefined
        }
        const perVendor = new Map<string, double>()
        let sum: double = 0.0
        let contributed: int = 0
        for (let i = 0; i < this.models.length; i++) {
            const p = this.models[i].run(planar, output)
            perVendor.set(this.models[i].vendor, p)
            if (p >= 0.0) {
                sum += p
                contributed++
            }
        }
        if (contributed === 0) {
            return undefined
        }
        return new GuidelineScores(sum / contributed.toDouble(), perVendor, contributed)
    }

    close(): void {
        for (let i = 0; i < this.models.length; i++) {
            this.models[i].close()
        }
        this.models = []
        if (this.planar !== undefined) {
            this.planar!.close()
            this.planar = undefined
        }
        if (this.output !== undefined) {
            this.output!.close()
            this.output = undefined
        }
    }
}

/**
 * Deterministic center-aligned nearest index: (2d + 1) * s / (2n), integer
 * floor — no float, no tie ambiguity. This is the framework preprocessing
 * CONTRACT: the parity reference (parity/reference/resnet50.npz) is generated
 * with the identical integer formula, so framework == reference by
 * construction while staying within the nearest-resize family of the SPbU
 * original (PIL's float quirks on exact ties are not reproducible portably).
 */
function nearestCenterIndex(d: int, s: int, n: int): int {
    const idx = (2 * d + 1) * s / (2 * n)
    return idx < s ? idx : s - 1
}

/**
 * RGBA frame -> planar float32 RGB 0..1 (CHW) at size x size, NEAREST
 * center-aligned sampling (see nearestCenterIndex).
 * Exported for the parity demo so it exercises the identical code path.
 */
export function rgbaToPlanarRgbNearestCenter(frame: PixelFrame, out: DirectBuffer, size: int): void {
    const srcW = frame.width
    const srcH = frame.height
    if (srcW <= 0 || srcH <= 0) {
        throw new Error("FrameOps: empty source frame")
    }
    const rgba = frame.rgba
    const pixels: int = size * size
    const planeBytes: int = pixels * 4
    const cols: int[] = []
    for (let dx: int = 0; dx < size; dx++) {
        cols.push(nearestCenterIndex(dx, srcW, size))
    }
    for (let dy: int = 0; dy < size; dy++) {
        const safeSy = nearestCenterIndex(dy, srcH, size)
        const rowOff = safeSy * srcW * 4
        const dstRow = dy * size
        for (let dx: int = 0; dx < size; dx++) {
            const src = rowOff + cols[dx] * 4
            const i = dstRow + dx
            out.writeFloat32(i * 4, ((rgba.readInt8(src) & 0xff).toDouble() / 255.0).toFloat())
            out.writeFloat32(planeBytes + i * 4, ((rgba.readInt8(src + 1) & 0xff).toDouble() / 255.0).toFloat())
            out.writeFloat32(2 * planeBytes + i * 4, ((rgba.readInt8(src + 2) & 0xff).toDouble() / 255.0).toFloat())
        }
    }
}
