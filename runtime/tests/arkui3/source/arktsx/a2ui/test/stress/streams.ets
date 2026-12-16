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
 * Generators for the A2UI wire-format JSON stream consumed by `A2UIParser`
 * (a2uiParser.ets). Field names mirror exactly what the parser expects:
 *   - top-level:  { "version": "v0.9", "<op>": { ... } }
 *   - component:  { "component": "<Type>", "id": "<id>", ... }
 *
 * These build the same command stream the real server sends, so the stress harness
 * exercises the full `JsonAccumulatingReader` -> `SurfaceCommandReader` -> `A2UIParser`
 * -> `SurfaceManager` -> renderer pipeline.
 */

function jsonStr(s: string): string {
    // Content is harness-generated (alphanumeric only); no escaping needed.
    return "\"" + s + "\""
}

// --- Top-level messages -----------------------------------------------------

export function createSurfaceMessage(surfaceId: string, catalogId: string = "stress"): string {
    return "{\"version\":\"v0.9\",\"createSurface\":{\"surfaceId\":" + jsonStr(surfaceId) +
        ",\"catalogId\":" + jsonStr(catalogId) + "}}"
}

export function deleteSurfaceMessage(surfaceId: string): string {
    return "{\"version\":\"v0.9\",\"deleteSurface\":{\"surfaceId\":" + jsonStr(surfaceId) + "}}"
}

export function updateComponentsMessage(surfaceId: string, componentsJson: string): string {
    return "{\"version\":\"v0.9\",\"updateComponents\":{\"surfaceId\":" + jsonStr(surfaceId) +
        ",\"components\":" + componentsJson + "}}"
}

export function updateDataModelMessage(surfaceId: string, path: string, valueJson: string): string {
    return "{\"version\":\"v0.9\",\"updateDataModel\":{\"surfaceId\":" + jsonStr(surfaceId) +
        ",\"path\":" + jsonStr(path) + ",\"value\":" + valueJson + "}}"
}

// --- Component JSON ---------------------------------------------------------

export function textComponent(id: string, text: string): string {
    return "{\"component\":\"Text\",\"id\":" + jsonStr(id) + ",\"text\":" + jsonStr(text) + "}"
}

export function columnComponent(id: string, childIds: string[]): string {
    let arr = ""
    for (let i = 0; i < childIds.length; i++) {
        if (i > 0) arr += ","
        arr += jsonStr(childIds[i])
    }
    return "{\"component\":\"Column\",\"id\":" + jsonStr(id) + ",\"children\":[" + arr + "]}"
}

/** A Text whose content is a DataBinding (resolved from the data model at `path`). */
export function boundTextComponent(id: string, path: string): string {
    return "{\"component\":\"Text\",\"id\":" + jsonStr(id) + ",\"text\":{\"path\":" + jsonStr(path) + "}}"
}

/** Build an `updateComponents` message with arbitrary components JSON. */
export function updateComponentsRaw(surfaceId: string, componentsJson: string): string {
    return updateComponentsMessage(surfaceId, componentsJson)
}

/**
 * Build an `updateComponents` message that (re)creates a root Column with `n` Text
 * children on the given surface. Re-sending this on the same surface exercises
 * `SurfaceState.createComponent()` overwriting existing ids — the prime leak suspect
 * on the streaming UI update path (state.ets:322 does `components.set(id, …)`
 * without disposing the previous MutableState).
 */

/**
 * A tree whose children are Images, one DISTINCT url per cycle. Distinct urls
 * are the point: an image cache keyed by url decodes each one afresh, which is
 * what a photo-heavy slide does beat after beat. Local `file://` paths keep the
 * measurement off the network.
 *
 * NOTE: this harness applies messages to a SurfaceManager but does NOT compose
 * the surface into a rendered tree, so Image nodes never load or decode here —
 * with images or without, RSS follows the same curve. Measuring the image term
 * needs a probe that renders (composes `Surface(id)` and draws), which is what
 * the billboard client does; this builder is the message half of that.
 */
export function buildImageTreeUpdateMessage(surfaceId: string, n: int, tag: string, urlPrefix: string, idPrefix: string = "img"): string {
    const childIds: string[] = []
    const comps: string[] = []
    for (let i = 0; i < n; i++) {
        const id = idPrefix + "-" + i.toString()
        childIds.push(id)
        comps.push("{\"component\":\"Image\",\"id\":" + jsonStr(id)
            + ",\"url\":" + jsonStr(urlPrefix + tag + "-" + i.toString() + ".jpg")
            + ",\"width\":200,\"height\":150}")
    }
    comps.push(columnComponent("root", childIds))
    return updateComponentsMessage(surfaceId, "[" + comps.join(",") + "]")
}

export function buildTreeUpdateMessage(surfaceId: string, n: int, tag: string, idPrefix: string = "t"): string {
    const childIds: string[] = []
    const comps: string[] = []
    for (let i = 0; i < n; i++) {
        const id = idPrefix + "-" + i.toString()
        childIds.push(id)
        comps.push(textComponent(id, tag + "-" + i.toString()))
    }
    comps.push(columnComponent("root", childIds))
    return updateComponentsMessage(surfaceId, "[" + comps.join(",") + "]")
}

// --- Scenario stream builders ----------------------------------------------
// Each returns the full list of JSON messages for one scenario run.

export interface StreamScenarioConfig {
    surfaceId: string
    iterations: int      // number of same-surface update cycles
    treeChildren: int    // texts per tree rebuild
    dataModelPaths: int  // distinct paths churned per cycle
    /**
     * Reuse one id set across cycles instead of minting fresh ids each cycle.
     * Fresh ids model a stream that appends new components (the component map
     * legitimately grows); stable ids model a slide that is replaced in place,
     * which is what the billboard server sends (`gen-<index>` ids), so a leak
     * that survives this setting is not component-map growth.
     */
    // @SuppressWarnings("optional-interface-property")
    stableIds?: boolean
    /**
     * When set, each cycle's tree carries images with distinct urls under this
     * prefix (see buildImageTreeUpdateMessage) — the image-cache churn a photo
     * slide produces.
     */
    // @SuppressWarnings("optional-interface-property")
    imageUrlPrefix?: string
}

/**
 * Flagship scenario: one persistent surface, updated repeatedly.
 * Cycle k: rebuild the component tree (updateComponents) + churn `dataModelPaths`
 * dynamic values between string/number/boolean (forces disposeAndDeleteState on the
 * other typed maps). This is the "LLM streaming into one chat surface" pattern.
 */
export function buildSameSurfaceUpdateStream(cfg: StreamScenarioConfig): string[] {
    const out: string[] = []
    out.push(createSurfaceMessage(cfg.surfaceId))
    for (let k = 0; k < cfg.iterations; k++) {
        const prefix = cfg.stableIds === true ? "iter" : "iter" + k.toString()
        // Fresh ids (stableIds === false) must mint a NEW component id each
        // cycle so the component map legitimately grows — the scenario the leak
        // harness distinguishes from in-place replacement. The id prefix is
        // decoupled from `prefix` (the text/url label) so a fixed label still
        // yields stable ids.
        const idPrefix = cfg.stableIds === true ? "c" : "c" + k.toString()
        const imagePrefix = cfg.imageUrlPrefix
        if (imagePrefix !== undefined) {
            out.push(buildImageTreeUpdateMessage(cfg.surfaceId, cfg.treeChildren, prefix, imagePrefix, idPrefix))
        } else {
            out.push(buildTreeUpdateMessage(cfg.surfaceId, cfg.treeChildren, prefix, idPrefix))
        }
        for (let p = 0; p < cfg.dataModelPaths; p++) {
            const path = "/v" + p.toString()
            // Alternate types so setDynamic*Value churns the other maps each time.
            const mod = (k + p) % 3
            if (mod === 0) {
                out.push(updateDataModelMessage(cfg.surfaceId, path, jsonStr("s-" + k.toString())))
            } else if (mod === 1) {
                out.push(updateDataModelMessage(cfg.surfaceId, path, (k * 10 + p).toString()))
            } else {
                out.push(updateDataModelMessage(cfg.surfaceId, path, ((k + p) % 2 === 0) ? "true" : "false"))
            }
        }
    }
    out.push(deleteSurfaceMessage(cfg.surfaceId))
    return out
}

/**
 * Many short-lived surfaces: create -> small tree -> delete, repeated. Stresses
 * surface-level disposal (`_surfaceStatesMap`, `surfaceIds`, SurfaceState.dispose).
 */
export function buildSurfaceLifecycleStream(surfaceCount: int, treeChildren: int): string[] {
    const out: string[] = []
    for (let s = 0; s < surfaceCount; s++) {
        const id = "s" + s.toString()
        out.push(createSurfaceMessage(id))
        out.push(buildTreeUpdateMessage(id, treeChildren, "life" + s.toString()))
        out.push(deleteSurfaceMessage(id))
    }
    return out
}

/** Approximate total bytes of a message list (for KB/s reporting). */
export function streamBytes(messages: string[]): int {
    let total = 0
    for (const m of messages) total += m.length
    return total
}
