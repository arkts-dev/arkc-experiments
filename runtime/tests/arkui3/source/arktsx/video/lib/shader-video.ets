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

import { RuntimeEffect, RuntimeShaderBuilder, ImageFilter, Paint, TileMode, Canvas, Surface, ClipMode, makeForShaderSafe } from "arktsx.graphics"
import { ShaderVideoSource, ShaderUniformEntry, UniformValue } from "./source"

/**
 * ShaderVideo generates animated visuals from SKSL shader code.
 *
 * Uses Skia's RuntimeEffect for shader compilation and RuntimeShaderBuilder
 * for setting uniforms. The shader is executed per-frame to produce
 * time-varying procedural visuals.
 *
 * SKSL shaders should declare:
 *   uniform float iTime;       - animation time in seconds
 *   uniform float2 iResolution; - surface dimensions in pixels
 *
 * Example SKSL:
 * ```
 * uniform float iTime;
 * uniform float2 iResolution;
 * half4 main(float2 fragCoord) {
 *     float2 uv = fragCoord / iResolution;
 *     float t = iTime * 0.5;
 *     vec3 col = vec3(0.5 + 0.5 * sin(t + uv.xyx + vec3(0,2,4)));
 *     return half4(col, 1.0);
 * }
 * ```
 */
function uniformValueEquals(a: UniformValue, b: UniformValue): boolean {
    if (typeof a === "number" && typeof b === "number") return a === b
    const arrayA = a as number[]
    const arrayB = b as number[]
    if (!Array.isArray(arrayA) || !Array.isArray(arrayB) || arrayA.length !== arrayB.length) return false
    for (let i = 0; i < arrayA.length; i++) {
        if (arrayA[i] !== arrayB[i]) return false
    }
    return true
}

export class ShaderVideo {
    private effect: RuntimeEffect | undefined
    private skslSource: string
    private customUniforms: ShaderUniformEntry[]
    private _compiled: boolean = false
    private _error: string = ""
    private timeUniformName: string = "iTime"
    private resolutionUniformName: string = "iResolution"
    private backgroundUniformName: string = "iBackground"

    get isCompiled(): boolean { return this._compiled }
    get error(): string { return this._error }

    constructor(source: ShaderVideoSource) {
        this.skslSource = source.sksl
        this.customUniforms = source.uniforms
        this.timeUniformName = source.timeUniformName
        this.resolutionUniformName = source.resolutionUniformName
        this.compile()
    }

    /** Set a custom uniform value */
    setUniform(name: string, value: UniformValue): void {
        // Skip identical pushes: the avatar driver sets ~20 uniforms per frame
        // and most stop changing once the springs settle — an unchanged value
        // then costs only the scan, not a splice + reallocation.
        for (let i = this.customUniforms.length - 1; i >= 0; i--) {
            if (this.customUniforms[i].name === name) {
                if (uniformValueEquals(this.customUniforms[i].value, value)) return
                this.customUniforms.splice(i, 1)
            }
        }
        this.customUniforms.push({ name: name, value: value })
    }

    /**
     * Render one frame of the shader animation to a canvas.
     * @param canvas Target canvas
     * @param x Left edge
     * @param y Top edge
     * @param w Width
     * @param h Height
     * @param timeSeconds Current animation time
     */
    renderFrame(canvas: Canvas, x: number, y: number, w: number, h: number, timeSeconds: number): void {
        if (!this._compiled) return
        const effect = this.effect
        if (!effect) return

        const builder = RuntimeShaderBuilder.makeFromRuntimeEffect(effect)

        // Set time and resolution uniforms
        builder.uniformFloat(this.timeUniformName, timeSeconds.toFloat())
        builder.uniformFloat2(this.resolutionUniformName, w.toFloat(), h.toFloat())

        // Set custom uniforms
        this.applyUniforms(builder)

        // Clip to target rect and draw shader
        canvas.save()
        canvas.clipRect(x.toFloat(), y.toFloat(), (x + w).toFloat(), (y + h).toFloat(), ClipMode.INTERSECT, true)

        // Use ImageFilter.makeRuntimeShader to create a shader with uniforms applied via builder
        // Note: sigma must be > 0, otherwise makeBlur returns nullptr
        const blurInput = ImageFilter.makeBlur(0.001f, 0.001f, TileMode.CLAMP, undefined, undefined)
        const paint = Paint.make()
        paint.imageFilter = ImageFilter.makeRuntimeShader(builder, this.backgroundUniformName, blurInput)
        canvas.drawRect(x.toFloat(), y.toFloat(), (x + w).toFloat(), (y + h).toFloat(), paint)
        paint.close()
        blurInput.close()

        canvas.restore()
        builder.close()
    }

    /**
     * Create a Paint with the shader applied, suitable for use with
     * the Effects system or direct canvas drawing.
     */
    makePaint(timeSeconds: number, width: number, height: number): Paint {
        const paint = Paint.make()
        if (!this._compiled) return paint
        const effect = this.effect
        if (!effect) return paint

        const builder = RuntimeShaderBuilder.makeFromRuntimeEffect(effect)
        builder.uniformFloat(this.timeUniformName, timeSeconds.toFloat())
        builder.uniformFloat2(this.resolutionUniformName, width.toFloat(), height.toFloat())
        this.applyUniforms(builder)

        // Wrap as image filter for compositing
        const blurInput = ImageFilter.makeBlur(0.001f, 0.001f, TileMode.CLAMP, undefined, undefined)
        paint.imageFilter = ImageFilter.makeRuntimeShader(builder, "iBackground", blurInput)
        blurInput.close()
        builder.close()

        return paint
    }

    /** Release the compiled shader effect */
    close(): void {
        const effect = this.effect
        if (effect) {
            effect.close()
            this.effect = undefined
        }
        this._compiled = false
    }

    // --- Private ---

    private compile(): void {
        console.log("[ShaderVideo] Compiling SKSL (" + this.skslSource.length.toString() + " chars)")
        console.log("[ShaderVideo] SKSL source:\n" + this.skslSource)
        const result = makeForShaderSafe(this.skslSource)
        if (result.effect !== undefined) {
            this.effect = result.effect
            this._compiled = true
            this._error = ""
            console.log("[ShaderVideo] Compilation succeeded")
        } else {
            this.effect = undefined
            this._compiled = false
            this._error = "SKSL compilation failed: " + result.error
            console.log("[ShaderVideo] " + this._error)
        }
    }

    private applyUniforms(builder: RuntimeShaderBuilder): void {
        for (let i = 0; i < this.customUniforms.length; i++) {
            const entry = this.customUniforms[i]
            if (Array.isArray(entry.value)) {
                const arr = entry.value as number[]
                if (arr.length >= 2) {
                    builder.uniformFloat2(entry.name, arr[0].toFloat(), arr[1].toFloat())
                } else if (arr.length === 1) {
                    builder.uniformFloat(entry.name, arr[0].toFloat())
                }
            } else {
                builder.uniformFloat(entry.name, (entry.value as number).toFloat())
            }
        }
    }
}
