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

// The scene vocabulary: a single Scene component that renders a 3D hero into a
// fixed-height band. The server authors it two ways:
//   * compact — a preset (turntable/showcase/orbit) plus a hero, which the
//     client expands into the full scene document; or
//   * exact — an inline koala.scene.v1 `spec` object.
// Both wrap the scene package's SceneDslSurface, so an LLM drops a 3D visual
// into a billboard slide with the same shape it uses for a Chart or Timeline.
//
// Hero models may be a bundled asset name (resolved against ARKUI3_ASSETS_DIR)
// or an http(s) URL (downloaded to a local cache before the native loader opens
// it — the loader takes a filesystem path, not a URL).

import { memo } from 'arkui.incremental.runtime.annotations'
import { rememberAsyncStateWithKey } from 'arkui.incremental.runtime'
import { ComponentCommonOptions } from "arktsx.a2ui"
import { Container, HttpBinaryFetcher, SizePolicy, Text, TextStyle } from "arktsx.ui"
import { currentSlideTheme } from "arktsx.preso"
import { ensureDirSync, Process, writeBinarySync } from "arktsx.io"
import {
    ColorRGBA,
    expandScenePreset,
    parsePrimitiveType,
    parseScenePreset,
    parseSceneSpecElement,
    PrimitiveType,
    SceneDslSurface,
    ScenePresetOptions,
    SceneSpec,
} from "arktsx.scene"

// The scene draws in a fixed-height band: as a stretched child of a content
// column it could collapse to 0 or push siblings off-screen.
const SCENE_BAND_HEIGHT: int = 480

// Default offscreen render target when the server does not pin one (16:9).
const DEFAULT_SCENE_WIDTH: int = 960
const DEFAULT_SCENE_HEIGHT: int = 540

// Upper bounds for the offscreen target: these drive native GPU texture +
// DirectBuffer allocations, so a hostile server must not be able to request a
// multi-TB render surface.
const MAX_SCENE_WIDTH: int = 4096
const MAX_SCENE_HEIGHT: int = 4096

// Cache dir for downloaded models (relative to the process cwd).
const MODEL_CACHE_DIR: string = ".scene-cache"

function isHttpUrl(model: string): boolean {
    return model.startsWith("http://") || model.startsWith("https://")
}

/** A safe bundled-asset name: no traversal, no absolute path, no URL scheme. */
function isSafeModelName(model: string): boolean {
    if (model.length === 0) return false
    if (model.startsWith("/")) return false
    if (model.includes("..")) return false
    if (model.includes("\\")) return false
    if (model.includes("://")) return false
    return true
}

/** Downloads a model URL to the local cache; undefined on failure (model skipped). */
async function downloadModel(url: string, index: int): Promise<string | undefined> {
    try {
        const buffer = await HttpBinaryFetcher.fetchBinary(url)
        ensureDirSync(MODEL_CACHE_DIR)
        const path = `${MODEL_CACHE_DIR}/model-${Date.now()}-${index}.glb`
        writeBinarySync(path, buffer)
        buffer.close()
        return path
    } catch (e) {
        console.error(`[billboard] scene model download failed for ${url}: ${e}`)
        return undefined
    }
}

/** Parses a linear RGBA color as [r,g,b] or [r,g,b,a]; channels clamped to [0,1], NaN rejected. */
function parseColorRGBA(elem: jsonx.JsonElement | undefined): ColorRGBA | undefined {
    if (elem === undefined || elem.jsonType !== jsonx.JsonType.JsonArray) return undefined
    const arr = elem.asArray()
    if (arr.length < 3) return undefined
    const channel = (i: int): float => {
        const v = arr[i].tryAsDouble()
        if (v === undefined || v !== v) return 0.0f
        const clamped = v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v)
        return clamped.toFloat()
    }
    const alpha = arr.length >= 4 ? channel(3) : 1.0f
    return new ColorRGBA(channel(0), channel(1), channel(2), alpha)
}

export class BillboardSceneOptions extends ComponentCommonOptions {
    /** Exact koala.scene.v1 document (a JSON object) — the escape hatch. */
    spec?: jsonx.JsonElement
    /** Compact authoring surface: turntable | showcase | orbit. */
    preset?: string
    /** Hero model: a bundled asset name or an http(s) URL (compact form). */
    model?: string
    /** Hero primitive: cube | cone | cylinder | sphere (compact form, when no model). */
    primitive?: string
    /** Named material from the DSL palette (gold, copper, steel, …). */
    material?: string
    /** Uniform hero scale. */
    scale: float = 1.0f
    /** Turntable only: whether the hero rotates. */
    autoRotate: boolean = true
    /** Clear-color override as [r,g,b,a]. */
    background?: ColorRGBA
    /** Offscreen render width (clamped to [1, 4096]). */
    width: int = DEFAULT_SCENE_WIDTH
    /** Offscreen render height (clamped to [1, 4096]). */
    height: int = DEFAULT_SCENE_HEIGHT
    constructor() { super() }
    static fromJSON(jsonElement: jsonx.JsonElement): BillboardSceneOptions | undefined {
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) return undefined
        const base = ComponentCommonOptions.fromJSON(jsonElement)
        if (base === undefined) return undefined
        const options = new BillboardSceneOptions()
        options.id = base.id; options.accessibility = base.accessibility; options.rawJson = jsonElement
        const specElem = jsonElement.tryGetElement("spec")
        if (specElem !== undefined && specElem.jsonType === jsonx.JsonType.JsonObject) options.spec = specElem
        const presetElem = jsonElement.tryGetElement("preset")
        if (presetElem !== undefined && presetElem.jsonType === jsonx.JsonType.JsonString) options.preset = presetElem.asString()
        const modelElem = jsonElement.tryGetElement("model")
        if (modelElem !== undefined && modelElem.jsonType === jsonx.JsonType.JsonString) options.model = modelElem.asString()
        const primitiveElem = jsonElement.tryGetElement("primitive")
        if (primitiveElem !== undefined && primitiveElem.jsonType === jsonx.JsonType.JsonString) options.primitive = primitiveElem.asString()
        const materialElem = jsonElement.tryGetElement("material")
        if (materialElem !== undefined && materialElem.jsonType === jsonx.JsonType.JsonString) options.material = materialElem.asString()
        const scaleElem = jsonElement.tryGetElement("scale")
        if (scaleElem !== undefined && scaleElem.jsonType === jsonx.JsonType.JsonNumber) {
            const scale = scaleElem.tryAsDouble()
            // Reject NaN (v !== v) and implausible magnitudes so a hostile value
            // can't write Inf into the Filament transform.
            if (scale !== undefined && scale === scale && scale > 0.0 && scale <= 1.0e4) {
                options.scale = scale.toFloat()
            }
        }
        const autoElem = jsonElement.tryGetElement("autoRotate")
        if (autoElem !== undefined) {
            if (autoElem.jsonType === jsonx.JsonType.JsonTrue || autoElem.jsonType === jsonx.JsonType.JsonFalse) {
                options.autoRotate = autoElem.asBoolean()
            }
        }
        options.background = parseColorRGBA(jsonElement.tryGetElement("background"))
        const widthElem = jsonElement.tryGetElement("width")
        if (widthElem !== undefined && widthElem.jsonType === jsonx.JsonType.JsonNumber) {
            options.width = clampDimension(widthElem.tryAsLong(), DEFAULT_SCENE_WIDTH, MAX_SCENE_WIDTH)
        }
        const heightElem = jsonElement.tryGetElement("height")
        if (heightElem !== undefined && heightElem.jsonType === jsonx.JsonType.JsonNumber) {
            options.height = clampDimension(heightElem.tryAsLong(), DEFAULT_SCENE_HEIGHT, MAX_SCENE_HEIGHT)
        }
        return options
    }
}

/** Clamps a dimension to [1, max], falling back when absent or non-positive. */
function clampDimension(value: long | undefined, fallback: int, max: int): int {
    if (value === undefined || value <= 0) return fallback
    if (value > max) return max
    return value.toInt()
}

/** Builds the SceneSpec from either the exact or the compact form, or undefined when absent. */
function buildSceneSpec(options: BillboardSceneOptions): SceneSpec | undefined {
    const specElem = options.spec
    if (specElem !== undefined) return parseSceneSpecElement(specElem)
    const presetName = options.preset
    if (presetName !== undefined) {
        const preset = parseScenePreset(presetName)
        if (preset !== undefined) {
            const presetOptions = new ScenePresetOptions()
            presetOptions.preset = preset
            presetOptions.model = options.model
            presetOptions.material = options.material
            presetOptions.scale = options.scale
            presetOptions.autoRotate = options.autoRotate
            presetOptions.background = options.background
            presetOptions.primitive = parsePrimitiveType(options.primitive)
            // A sensible default so a bare preset still shows something.
            if (presetOptions.model === undefined && presetOptions.primitive === undefined) {
                presetOptions.primitive = PrimitiveType.SPHERE
            }
            return expandScenePreset(presetOptions)
        }
    }
    return undefined
}

/** A stable identity for the scene content, used to re-key the async build on real changes. */
function sceneKey(options: BillboardSceneOptions): string {
    const raw = options.rawJson
    if (raw === undefined) return ""
    return JSON.stringifyJsonElement(raw)
}

/**
 * Resolves every model reference to a loadable path: bundled names resolve
 * against the assets dir (traversal/absolute/URL-scheme rejected), http(s)
 * URLs are downloaded to the local cache first.
 */
async function resolveSceneModels(spec: SceneSpec, assetsDir: string): Promise<void> {
    let index = 0
    for (const node of spec.nodes) {
        const model = node.model
        if (model === undefined) continue
        if (isHttpUrl(model)) {
            node.model = await downloadModel(model, index)
        } else if (isSafeModelName(model)) {
            node.model = assetsDir.length > 0 ? `${assetsDir}/models/${model}` : `assets/models/${model}`
        } else {
            // Unsafe path (traversal/absolute/scheme) — drop it so the native
            // loader never opens an arbitrary filesystem path.
            node.model = undefined
        }
        index++
    }
}

@memo
export function BillboardScene(options: BillboardSceneOptions): void {
    // Re-keyed on the serialized component JSON: the spec is built (and URL
    // models downloaded) once per distinct content, re-run only when the
    // server actually changes the scene.
    const key = sceneKey(options)
    const sceneState = rememberAsyncStateWithKey<string, SceneSpec>(key,
        async (_k: string): Promise<SceneSpec | undefined> => {
            const spec = buildSceneSpec(options)
            if (spec === undefined) return undefined
            const assetsDir = Process.current().getEnv("ARKUI3_ASSETS_DIR")
            await resolveSceneModels(spec, assetsDir)
            return spec
        })
    const spec = sceneState.value
    if (spec === undefined) {
        // The placeholder is de-emphasised text, so it takes the muted text
        // role — `Color.Gray` was chosen against a light page and all but
        // vanished on the board's dark ground.
        Container({ widthPolicy: SizePolicy.Stretched, height: SCENE_BAND_HEIGHT }) {
            Text("building scene…", { fontSize: 12, color: currentSlideTheme().textMuted } as TextStyle)
        }
        return
    }
    Container({ widthPolicy: SizePolicy.Stretched, height: SCENE_BAND_HEIGHT }) {
        SceneDslSurface(spec, options.width, options.height)
    }
}
