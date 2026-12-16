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

import { ImageFilter, Paint, RuntimeEffect, RuntimeShaderBuilder, TileMode, makeForShaderSafe } from "arktsx.graphics"
import { AnimatedState, animatedState, timeAnimation, MutableState, constAnimation } from "arkui.incremental.runtime"
import { Effect } from "./effect"
import { UniformDecl, UNIFORM_TIME, UNIFORM_RESOLUTION, UNIFORM_MOUSE, UNIFORM_BACKGROUND, UNIFORM_STATIC_FLOAT, UNIFORM_CUSTOM_FLOAT } from "./uniform-decl"

function defaultShadertoyUniforms(): UniformDecl[] {
    return [
        new UniformDecl(UNIFORM_BACKGROUND, "iBackground"),
        new UniformDecl(UNIFORM_TIME, "iTime"),
        new UniformDecl(UNIFORM_RESOLUTION, "iResolution"),
        new UniformDecl(UNIFORM_MOUSE, "iMouse"),
    ]
}

function findBackgroundName(uniforms: UniformDecl[]): string {
    for (let i = 0; i < uniforms.length; i++) {
        if (uniforms[i].kind === UNIFORM_BACKGROUND) {
            return uniforms[i].name
        }
    }
    return "iBackground"
}

// Long-lived state: compiled SKSL, uniforms, enable/disable, pause control.
// Created once per ShaderEffect.create() call and shared across all per-frame ShaderEffect instances.
class ShaderEffectState {
    readonly runtimeEffect: RuntimeEffect | undefined
    readonly uniforms: UniformDecl[]
    readonly backgroundName: string
    readonly customFloats: Map<string, number>
    animation: AnimatedState<ShaderEffect> | undefined
    enabled: boolean = true

    // Reusable native peers, owned by the state so they survive the per-tick
    // ShaderEffect wrappers.
    //
    // Each frame re-evaluates the uniforms (iTime changes), and
    // SkImageFilters::RuntimeShader *snapshots* the builder when the filter is
    // built, so a filter per uniform change cannot be avoided — but it can be
    // made bounded: the filter from the previous make() is closed as soon as its
    // replacement exists, so at most one filter per effect is alive between
    // frames instead of one per frame waiting for GC finalization (~6 KB/frame
    // of native memory on an animated backdrop).
    private builder: RuntimeShaderBuilder | undefined
    private paint: Paint | undefined
    private filter: ImageFilter | undefined

    /** The paint used when the caller does not hand one in — created once. */
    reusablePaint(): Paint {
        let existing = this.paint
        if (existing === undefined) {
            existing = Paint.make()
            this.paint = existing
        }
        return existing
    }

    /** One builder per compiled effect, not one per per-frame wrapper. */
    builderFor(effect: RuntimeEffect): RuntimeShaderBuilder {
        let existing = this.builder
        if (existing === undefined) {
            existing = RuntimeShaderBuilder.makeFromRuntimeEffect(effect)
            this.builder = existing
        }
        return existing
    }

    /**
     * Adopt `next` as the current filter and release the one it replaces. Safe
     * mid-frame: consumers (the recorded picture) hold their own Skia reference,
     * so closing our wrapper only drops the reference that would otherwise live
     * until the next GC.
     */
    adoptFilter(next: ImageFilter): ImageFilter {
        const previous = this.filter
        this.filter = next
        if (previous !== undefined) previous.close()
        return next
    }

    constructor(skslSource: string, uniforms?: UniformDecl[]) {
        // Merged, not replaced. The four shadertoy uniforms are what every
        // shader written against this pipeline expects — `iBackground` is bound
        // as the filter's input, and a shader that divides by `iResolution`
        // renders nothing at all without it. A caller adding a uniform of its
        // own used to *lose* all four, which is a silent black frame rather than
        // an error: the shader still compiles, it just divides by zero.
        // A decl that repeats a default's name wins, so a caller can retarget
        // one (`new UniformDecl(UNIFORM_MOUSE, "iPointer")`).
        const merged: UniformDecl[] = defaultShadertoyUniforms()
        if (uniforms !== undefined) {
            for (let i = 0; i < uniforms.length; i++) {
                const incoming = uniforms[i]
                let replaced = false
                for (let j = 0; j < merged.length; j++) {
                    if (merged[j].name === incoming.name) {
                        merged[j] = incoming
                        replaced = true
                        break
                    }
                }
                if (!replaced) merged.push(incoming)
            }
        }
        this.uniforms = merged
        this.backgroundName = findBackgroundName(this.uniforms)
        this.customFloats = new Map<string, number>()

        const result = makeForShaderSafe(skslSource)
        if (result.effect !== undefined) {
            this.runtimeEffect = result.effect
        } else {
            this.runtimeEffect = undefined
            this.enabled = false
            throw new Error("[ShaderEffect] SKSL compilation failed: " + result.error)
        }
    }
}

// Thin per-frame wrapper: only time changes each animation tick.
// Expensive state (compiled SKSL, uniforms, customFloats) lives on ShaderEffectState.
export class ShaderEffect implements Effect {
    private time: long
    private state: ShaderEffectState

    // Set by ShaderSurface each frame — these MutableState objects are long-lived
    // (held by rememberMutableState in ShaderSurface), we just store the pointers.
    public widthState: MutableState<number> | undefined
    public heightState: MutableState<number> | undefined
    public mouseXState: MutableState<number> | undefined
    public mouseYState: MutableState<number> | undefined

    get width(): number { return this.widthState?.value ?? 100.0 }
    get height(): number { return this.heightState?.value ?? 100.0 }
    mouseX(): number { return this.mouseXState?.value ?? 0.5 }
    mouseY(): number { return this.mouseYState?.value ?? 0.5 }
    updateTime(time: long):void {
        this.time = time
    }

    // enabled delegates to long-lived state; pause/resume the animation on change
    get enabled(): boolean { return this.state.enabled }
    set enabled(value: boolean) {
        this.state.enabled = value
        // @SuppressWarnings("implicit-truthiness")
        if (this.state.animation) {
            this.state.animation!.paused = !value
        }
    }

    static create(skslSource: string, uniforms?: UniformDecl[]): AnimatedState<ShaderEffect> {
        const state = new ShaderEffectState(skslSource, uniforms)
        if (skslSource.indexOf("iTime") >= 0) {
            const animation = animatedState(timeAnimation((time: long): ShaderEffect => {
                return new ShaderEffect(time, state)
            }), false)
            animation.paused = false
            state.animation = animation
            return animation
        } else {
            return animatedState(constAnimation(new ShaderEffect(0, state)))
        }
    }

    static createShaderEffect(skslSource: string, uniforms?: UniformDecl[]): ShaderEffect {
        const state = new ShaderEffectState(skslSource, uniforms)
        return new ShaderEffect(0, state)
    }

    private constructor(time: long, state: ShaderEffectState) {
        this.time = time
        this.state = state
    }

    setUniformFloat(name: string, value: number): void {
        this.state.customFloats.set(name, value)
    }

    make(scale: number, providedPaint?: Paint): Paint {
        // The caller's paint is reused when offered (SurfaceDrawer keeps one per
        // node), and reset before re-filling: a fresh Paint per frame is a native
        // allocation that would otherwise live until the next GC.
        const paint = providedPaint ?? this.state.reusablePaint()
        paint.reset()
        const re = this.state.runtimeEffect
        // @SuppressWarnings("implicit-truthiness")
        if (this.state.enabled && re) {
            const time = this.time.toDouble() / 1000.0
            const w = this.width * scale
            const h = this.height * scale
            const builder = this.state.builderFor(re)

            for (let i = 0; i < this.state.uniforms.length; i++) {
                const decl = this.state.uniforms[i]
                if (decl.kind === UNIFORM_TIME) {
                    builder.uniformFloat(decl.name, time.toFloat())
                } else if (decl.kind === UNIFORM_RESOLUTION) {
                    builder.uniformFloat2(decl.name, w.toFloat(), h.toFloat())
                } else if (decl.kind === UNIFORM_MOUSE) {
                    builder.uniformFloat2(decl.name, this.mouseX().toFloat(), this.mouseY().toFloat())
                } else if (decl.kind === UNIFORM_STATIC_FLOAT) {
                    builder.uniformFloat(decl.name, decl.value.toFloat())
                } else if (decl.kind === UNIFORM_CUSTOM_FLOAT) {
                    builder.uniformFloat(decl.name, (this.state.customFloats.get(decl.name) ?? 0.0).toFloat())
                }
            }

            paint.imageFilter = this.state.adoptFilter(
                ImageFilter.makeRuntimeShader(builder, this.state.backgroundName, undefined))
        }
        return paint
    }
}
