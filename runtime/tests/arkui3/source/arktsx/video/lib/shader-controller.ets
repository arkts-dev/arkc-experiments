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

import { Canvas } from "arktsx.graphics"
import { ShaderVideo } from "./shader-video"
import { ShaderVideoSource, UniformValue } from "./source"

export class ShaderController {
    private shader: ShaderVideo | undefined
    private source: ShaderVideoSource
    private _timeMs: long = 0

    constructor(source: ShaderVideoSource) {
        this.source = source
    }

    get isCompiled(): boolean {
        const s = this.shader
        return s !== undefined && s.isCompiled
    }

    get error(): string {
        const s = this.shader
        return s !== undefined ? s.error : "Not initialized"
    }

    get timeMs(): long {
        return this._timeMs
    }

    setUniform(name: string, value: UniformValue): void {
        const s = this.shader
        if (s !== undefined) {
            s.setUniform(name, value)
        }
    }

    renderFrame(canvas: Canvas, x: int, y: int, w: int, h: int, timeSeconds: number): void {
        this._timeMs = (timeSeconds * 1000.0).toLong()
        const shader = this.getShader()
        if (shader !== undefined && shader.isCompiled) {
            shader.renderFrame(canvas, x, y, w, h, timeSeconds)
        }
    }

    close(): void {
        const s = this.shader
        if (s !== undefined) {
            s.close()
            this.shader = undefined
        }
    }

    private getShader(): ShaderVideo | undefined {
        if (this.shader === undefined) {
            console.log("[ShaderController] Initializing shader...")
            const sv = new ShaderVideo(this.source)
            this.shader = sv
            if (sv.isCompiled) {
                console.log("[ShaderController] Shader compiled OK")
            } else {
                console.log("[ShaderController] Shader FAILED: " + sv.error)
            }
        }
        return this.shader
    }
}
