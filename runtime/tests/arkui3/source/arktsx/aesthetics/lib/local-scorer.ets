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
 * L2 — local no-reference scorer over the on-device ncnn runtime (arktsx.cv
 * InferenceSession). Single-logit models read through a sigmoid; N-bin
 * distribution models read as the softmax expectation over 0..1.
 */

import { DirectBuffer, mapFileSync, Process } from "arktsx.io"
import { FrameOps, InferenceSession } from "arktsx.cv"
import { PixelFrame } from "./pixel-frame"

// ncnn packs the output for SIMD/Vulkan (the NIMA 10-bin head arrives as an
// elempack×10 buffer — 4×10 fp16 on Vulkan, 8×10 fp32 on CPU). Keep headroom for
// the packed form; interpretOutput reads only the true 10 bins.
const MAX_OUTPUT_FLOATS: int = 128
const NIMA_OUTPUT_BINS: int = 10
const DEFAULT_INPUT_SIZE: int = 224

export class LocalAestheticScorer {
    private paramPath: string
    private binPath: string
    private inputWidth: int
    private inputHeight: int
    private session: InferenceSession | undefined = undefined
    private paramBuf: DirectBuffer | undefined = undefined
    private binBuf: DirectBuffer | undefined = undefined
    private resized: DirectBuffer | undefined = undefined
    /** Planar RGB float32 (3 × w × h) — the ncnn input, preprocessed to [-1,1]. */
    private input: DirectBuffer | undefined = undefined
    private output: DirectBuffer | undefined = undefined

    constructor(paramPath: string, binPath: string, inputWidth: int = DEFAULT_INPUT_SIZE, inputHeight: int = DEFAULT_INPUT_SIZE) {
        this.paramPath = paramPath
        this.binPath = binPath
        this.inputWidth = inputWidth
        this.inputHeight = inputHeight
    }

    /** Build from AESTHETICS_L2_{PARAM,BIN,WIDTH,HEIGHT} env overrides. */
    static fromEnv(): LocalAestheticScorer {
        const env = Process.current()
        const paramPath = env.getEnv("AESTHETICS_L2_PARAM")
        const binPath = env.getEnv("AESTHETICS_L2_BIN")
        const widthText = env.getEnv("AESTHETICS_L2_WIDTH")
        const heightText = env.getEnv("AESTHETICS_L2_HEIGHT")
        let width: int = DEFAULT_INPUT_SIZE
        let height: int = DEFAULT_INPUT_SIZE
        if (widthText.length > 0) {
            width = parsePositiveInt(widthText, DEFAULT_INPUT_SIZE)
        }
        if (heightText.length > 0) {
            height = parsePositiveInt(heightText, DEFAULT_INPUT_SIZE)
        }
        return new LocalAestheticScorer(paramPath, binPath, width, height)
    }

    /** Load weights; returns false (never throws) when unavailable or broken. */
    load(): boolean {
        if (this.paramPath.length === 0 || this.binPath.length === 0) {
            return false
        }
        let paramBuf: DirectBuffer | undefined = undefined
        let binBuf: DirectBuffer | undefined = undefined
        try {
            paramBuf = mapFileSync(this.paramPath)
            binBuf = mapFileSync(this.binPath)
        } catch (unreadableWeights) {
            // mapFileSync throws when the file is absent/unreadable — L2 is
            // simply unavailable, never fatal to the cascade.
            if (paramBuf !== undefined) paramBuf.close()
            // @SuppressWarnings("constant-condition")
            if (binBuf !== undefined) binBuf.close()
            this.session = undefined
            return false
        }
        // The try above returns on failure, so both mappings are non-null here;
        // assert once for the codegen (ArkTS loses narrowing across try/catch).
        const mappedParam: DirectBuffer = paramBuf
        const mappedBin: DirectBuffer = binBuf
        const session = InferenceSession.create()
        // GPU first (the InferenceSession default): the MobileNet graph runs
        // on Vulkan, and ncnn falls back to CPU when no device is present.
        session.setNumThreads(2)
        if (session.loadParam(mappedParam.address(), mappedParam.length()) !== 0 ||
            session.loadModel(mappedBin.address(), mappedBin.length()) !== 0) {
            session.close()
            mappedParam.close()
            mappedBin.close()
            return false
        }
        this.session = session
        this.paramBuf = mappedParam
        this.binBuf = mappedBin
        this.resized = new DirectBuffer(this.inputWidth * this.inputHeight * 4)
        this.input = new DirectBuffer(this.inputWidth * this.inputHeight * 3 * 4)
        this.output = new DirectBuffer(MAX_OUTPUT_FLOATS * 4)
        return true
    }

    isAvailable(): boolean {
        return this.session !== undefined
    }

    /**
     * Score a frame in 0..1, or undefined when the scorer is not loaded.
     * Never throws on inference failure — the cascade treats that as a skip.
     */
    score(frame: PixelFrame): double | undefined {
        const session = this.session
        const resized = this.resized
        const input = this.input
        const output = this.output
        if (session === undefined || resized === undefined || input === undefined || output === undefined) {
            return undefined
        }
        try {
            FrameOps.resizeRgba(frame.rgba, frame.width, frame.height, resized, this.inputWidth, this.inputHeight)
            // The ncnn graph takes 3-channel float32 in [-1,1] (MobileNet
            // preprocess_input) — the native op converts the uint8 resize
            // output to planar RGB float32 in one SIMD pass.
            FrameOps.rgbaToPlanarFloat(resized, this.inputWidth, this.inputHeight, input)
            if (session.setInput(input.address(), this.inputWidth, this.inputHeight, 3) !== 0) {
                return undefined
            }
            const written = session.run(output.address(), output.length())
            if (written <= 0) {
                return undefined
            }
            // The packed output is elempack×10 floats; only the first 10 are the
            // real logits. readFloat32 reads them in order.
            return interpretOutput(output, NIMA_OUTPUT_BINS)
        } catch (frameRejected) {
            // Frame shape vs model input mismatch (FrameOps sizing) — skip.
            if (frameRejected.message.startsWith("FrameOps")) {
                return undefined
            }
            throw frameRejected
        }
    }

    /** Session first, then the mapped weights (ncnn references them). */
    close(): void {
        if (this.session !== undefined) {
            this.session!.close()
            this.session = undefined
        }
        if (this.resized !== undefined) {
            this.resized!.close()
            this.resized = undefined
        }
        if (this.input !== undefined) {
            this.input!.close()
            this.input = undefined
        }
        if (this.output !== undefined) {
            this.output!.close()
            this.output = undefined
        }
        if (this.paramBuf !== undefined) {
            this.paramBuf!.close()
            this.paramBuf = undefined
        }
        if (this.binBuf !== undefined) {
            this.binBuf!.close()
            this.binBuf = undefined
        }
    }
}

/** Single logit -> sigmoid; multi-bin -> softmax expectation over 0..1. */
function interpretOutput(output: DirectBuffer, floatCount: int): double {
    if (floatCount <= 0) return -1.0
    if (floatCount === 1) {
        const logit = output.readFloat32(0)
        return 1.0 / (1.0 + Math.exp(-logit.toDouble()))
    }
    let expSum: double = 0.0
    const exps: double[] = []
    for (let i = 0; i < floatCount; i++) {
        const e = Math.exp(output.readFloat32(i * 4).toDouble())
        exps.push(e)
        expSum += e
    }
    if (expSum <= 0.0) return -1.0
    let expectation: double = 0.0
    const span = (floatCount - 1).toDouble()
    for (let i = 0; i < floatCount; i++) {
        const weight = exps[i] / expSum
        expectation += weight * (i.toDouble() / span)
    }
    return expectation
}

function parsePositiveInt(text: string, fallback: int): int {
    const parsed = parseInt(text)
    if (isNaN(parsed) || parsed <= 0) {
        return fallback
    }
    return parsed.toInt()
}
