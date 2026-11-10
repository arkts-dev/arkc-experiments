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
 * External-resource detection for the measure harness.
 *
 * Components that load content over the network (images, video, audio, web
 * views, map tiles) render nondeterministically in CI: at the settled frame
 * the resource may be loaded, failed, or still in flight. The harness drops
 * those components from its *report* so the baseline does not flap on network
 * reachability. Real analysis still judges them — this filter touches only the
 * harness's assessment input, never the aesthetics cascade itself.
 */

const EXTERNAL_URL_KEYS: string[] = ["url", "src", "imageUrl", "tileServer"]

/** Component kinds that always load network content, even without an absolute URL. */
const ALWAYS_EXTERNAL_COMPONENTS: string[] = ["Map"]

/** Recursion depth cap for the JSON walk (case files are small; anything deeper is hostile). */
const MAX_DEPTH: int = 64

/** True when the text is an absolute network URL. */
export function isExternalUrl(text: string): boolean {
    return text.startsWith("http://") || text.startsWith("https://")
}

/**
 * The jsonx component ids whose definition references an external URL, from a
 * case's raw command messages. De-duplicated, in first-seen order.
 */
export function collectExternalComponentIds(messages: string[]): string[] {
    const found = new Map<string, boolean>()
    for (let i = 0; i < messages.length; i++) {
        let element: jsonx.JsonElement
        try {
            element = JSON.parseJsonElement(messages[i])
        } catch (_notJson) {
            continue
        }
        collectFromElement(element, found)
    }
    const ids: string[] = []
    for (const id of found.keys()) {
        ids.push(id)
    }
    return ids
}

function collectFromElement(element: jsonx.JsonElement, out: Map<string, boolean>): void {
    collectFromElementDepth(element, out, 0)
}

/** Nesting cap so a hostile/deeply-nested input cannot overflow the stack. */
function collectFromElementDepth(element: jsonx.JsonElement, out: Map<string, boolean>, depth: int): void {
    if (depth > MAX_DEPTH) return
    const type = element.jsonType
    if (type === jsonx.JsonType.JsonObject) {
        if (isExternalComponent(element)) {
            const id = element.tryGetElement("id")
            if (id !== undefined && id.jsonType === jsonx.JsonType.JsonString) {
                const idText = id.asString()
                if (idText.length > 0) {
                    out.set(idText, true)
                }
            }
        }
        for (const entry of element) {
            const value = entry[1]
            collectFromElementDepth(value, out, depth + 1)
        }
    } else if (type === jsonx.JsonType.JsonArray) {
        for (const child of element.asArray()) {
            collectFromElementDepth(child, out, depth + 1)
        }
    }
}

function isExternalComponent(element: jsonx.JsonElement): boolean {
    // Map tiles come from a relative `/tiles/` template served by the grasp
    // server, so the case JSON carries no http(s) URL to match — the kind is
    // the signal.
    const component = element.tryGetElement("component")
    if (component !== undefined && component.jsonType === jsonx.JsonType.JsonString) {
        const kind = component.asString()
        for (let i = 0; i < ALWAYS_EXTERNAL_COMPONENTS.length; i++) {
            if (kind === ALWAYS_EXTERNAL_COMPONENTS[i]) return true
        }
    }
    for (let i = 0; i < EXTERNAL_URL_KEYS.length; i++) {
        const value = element.tryGetElement(EXTERNAL_URL_KEYS[i])
        if (value !== undefined && value.jsonType === jsonx.JsonType.JsonString) {
            if (isExternalUrl(value.asString())) {
                return true
            }
        }
    }
    return false
}
