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

import { Blender, ColorFilter, Data, Matrix33, Shader, RuntimeEffect } from "../generated"
import { pointer } from "@koalaui/interop"

export interface RuntimeEffectResult {
    effect: RuntimeEffect | undefined
    error: string
}

function createPointerArrayBuffer(children: Array<Shader | ColorFilter | Blender> | undefined): ArrayBuffer {
    if (!children || children.length === 0) {
        return new ArrayBuffer(0)
    }
    const int32 = new Int32Array(children.length * 2)
    const buffer = int32.buffer

    for (let i = 0; i < children.length; i++) {
        // @SuppressWarnings("union-property")
        let ptr = children[i].ptr
        // Each masked 32-bit word is exact in the typed array setter's double input.
        int32[i * 2] = (ptr & 0xFFFFFFFF).toDouble();
        int32[i * 2 + 1] = ((ptr >>> 32) & 0xFFFFFFFF).toDouble();
    }

    return buffer
}

/** Safe wrapper that catches compilation errors instead of crashing */
export function makeForShaderSafe(sksl: string): RuntimeEffectResult {
    try {
        const effect = RuntimeEffect.makeForShader(sksl)
        return { effect: effect, error: "" }
    } catch (e) {
        return { effect: undefined, error: String(e) }
    }
}

export function makeShader(this: RuntimeEffect, uniform?: Data, children?: Array<Shader | ColorFilter | Blender>, matrix?: Matrix33): Shader | undefined {
        const childrenPointers = createPointerArrayBuffer(children)
        return this.makeShaderInternal(uniform, childrenPointers, matrix)
    }

export function makeColorFilter(this: RuntimeEffect, uniform?: Data, children?: Array<Shader | ColorFilter | Blender>): ColorFilter | undefined {
    const childrenPointers = createPointerArrayBuffer(children)
    return this.makeColorFilterInternal(uniform, childrenPointers)
}

export function makeBlender(this: RuntimeEffect, uniform?: Data, children?: Array<Shader | ColorFilter | Blender>): Blender | undefined {
    const childrenPointers = createPointerArrayBuffer(children)
    return this.makeBlenderInternal(uniform, childrenPointers)
}
