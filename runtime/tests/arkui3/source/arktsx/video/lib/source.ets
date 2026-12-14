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
 * Video source types for the video module.
 * Provides network, file, and shader-based video sources.
 */

export enum VideoSourceType {
    Network = "network",
    File = "file",
    Shader = "shader",
}

/** Discriminated source type identifier */
/** Base interface for all video sources */
export interface VideoSource {
    readonly type: VideoSourceType
}

/**
 * Network video source - fetches animated images (GIF, WebP) from a URL.
 * Uses HttpClient for network I/O and DirectBuffer for binary data.
 */
export class NetworkVideoSource implements VideoSource {
    readonly type: VideoSourceType = VideoSourceType.Network
    url: string
    headers?: string[]

    constructor(url: string, headers?: string[]) {
        this.url = url
        this.headers = headers
    }
}

/**
 * File video source - reads animated images from a local file path.
 * Uses Data.makeFromFileName() to load file contents.
 */
export class FileVideoSource implements VideoSource {
    readonly type: VideoSourceType = VideoSourceType.File
    path: string

    constructor(path: string) {
        this.path = path
    }
}

/** Type for a user-defined shader uniform value */
export type UniformValue = number | number[]

/** A named uniform with its value */
export interface ShaderUniformEntry {
    name: string
    value: UniformValue
}

/**
 * Shader video source - generates animated visuals from SKSL shader code.
 * Uses RuntimeEffect for shader compilation and RuntimeShaderBuilder for uniforms.
 */
export class ShaderVideoSource implements VideoSource {
    readonly type: VideoSourceType = VideoSourceType.Shader
    sksl: string
    uniforms: ShaderUniformEntry[]
    /** Name of the time uniform (default: "iTime") */
    timeUniformName: string = "iTime"
    /** Name of the resolution uniform (default: "iResolution") */
    resolutionUniformName: string = "iResolution"

    constructor(sksl: string, uniforms?: ShaderUniformEntry[]) {
        this.sksl = sksl
        this.uniforms = uniforms !== undefined ? uniforms : [] as ShaderUniformEntry[]
    }

    setFloat(name: string, value: number): void {
        this.uniforms.push({ name, value })
    }

    setFloat2(name: string, v1: number, v2: number): void {
        this.uniforms.push({ name, value: [v1, v2] })
    }

    removeUniform(name: string): void {
        for (let i = this.uniforms.length - 1; i >= 0; i--) {
            if (this.uniforms[i].name === name) {
                this.uniforms.splice(i, 1)
            }
        }
    }
}
