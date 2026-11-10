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

import { UniformDecl, UNIFORM_TIME, UNIFORM_RESOLUTION, UNIFORM_MOUSE, UNIFORM_BACKGROUND, UNIFORM_STATIC_FLOAT, UNIFORM_CUSTOM_FLOAT } from "./uniform-decl"
import { ShaderEffect } from "./shader-effect"
import { AnimatedState } from "arkui.incremental.runtime"

export class ShaderEffectBuilder {
    private skslSource: string = ""
    private uniforms: UniformDecl[] = []

    constructor(skslSource: string) {
        this.skslSource = skslSource
    }

    static from(skslSource: string): ShaderEffectBuilder {
        return new ShaderEffectBuilder(skslSource)
    }

    static shadertoy(skslSource: string): AnimatedState<ShaderEffect> {
        return ShaderEffectBuilder.from(skslSource)
            .background("iBackground")
            .time("iTime")
            .resolution("iResolution")
            .mouse("iMouse")
            .build()
    }

    time(name: string): ShaderEffectBuilder {
        this.uniforms.push(new UniformDecl(UNIFORM_TIME, name))
        return this
    }

    resolution(name: string): ShaderEffectBuilder {
        this.uniforms.push(new UniformDecl(UNIFORM_RESOLUTION, name))
        return this
    }

    mouse(name: string): ShaderEffectBuilder {
        this.uniforms.push(new UniformDecl(UNIFORM_MOUSE, name))
        return this
    }

    background(name: string): ShaderEffectBuilder {
        this.uniforms.push(new UniformDecl(UNIFORM_BACKGROUND, name))
        return this
    }

    staticFloat(name: string, value: number): ShaderEffectBuilder {
        const decl = new UniformDecl(UNIFORM_STATIC_FLOAT, name)
        decl.value = value
        this.uniforms.push(decl)
        return this
    }

    customFloat(name: string): ShaderEffectBuilder {
        this.uniforms.push(new UniformDecl(UNIFORM_CUSTOM_FLOAT, name))
        return this
    }

    build(): AnimatedState<ShaderEffect> {
        return ShaderEffect.create(this.skslSource, this.uniforms)
    }
}
