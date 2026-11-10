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

// Stub converter: genui → arkui3.
// TODO: full schema conversion (content→text, styles flattening, component name
// normalisation, Button child synthesis, etc.) — see ANALYSIS.md Phase 2.
//
// For now this creates a single surface with a Text root that displays the raw
// LLM response, so general-suite cases render *something* instead of a blank card.

const CATALOG_ID: string = "chat"
const VERSION: string = "v0.9"

// Assemble an A2UI wire message envelope: {"version": VERSION, <kind>: <payload>}.
function envelope(kind: string, payload: jsonx.JsonElement): string {
    const root: jsonx.JsonElement = new jsonx.JsonElement()
    root.setElement("version", jsonx.JsonElement.createString(VERSION))
    root.setElement(kind, payload)
    return JSON.stringifyJsonElement(root)
}

// Build a component node object with its mandatory id + component kind.
function componentNode(id: string, name: string): jsonx.JsonElement {
    const node: jsonx.JsonElement = new jsonx.JsonElement()
    node.setElement("id", jsonx.JsonElement.createString(id))
    node.setElement("component", jsonx.JsonElement.createString(name))
    return node
}

// Build an updateComponents envelope holding the given component list.
function updateComponents(surfaceId: string, components: jsonx.JsonElement[]): string {
    const update: jsonx.JsonElement = new jsonx.JsonElement()
    update.setElement("surfaceId", jsonx.JsonElement.createString(surfaceId))
    update.setElement("components", jsonx.JsonElement.createArray(components))
    return envelope("updateComponents", update)
}

/**
 * Stub: create a surface with a single Text root showing the raw genui response.
 * @param genuiResponse  raw model response (displayed as-is in stub Text component)
 * @param surfaceId      target surface id
 * @returns              JSONL envelopes for StreamProcessor
 */
export function convertGenuiToArkui3(genuiResponse: string, surfaceId: string): string[] {
    // Truncate raw response for display.
    const maxDisplay: int = 1500
    const raw: string = genuiResponse.length > maxDisplay
        ? genuiResponse.substring(0, maxDisplay) + "\n...(truncated)"
        : genuiResponse

    const result: string[] = []

    // createSurface
    const theme: jsonx.JsonElement = new jsonx.JsonElement()
    theme.setElement("primaryColor", jsonx.JsonElement.createString("#FF6B35"))
    const createSurface: jsonx.JsonElement = new jsonx.JsonElement()
    createSurface.setElement("surfaceId", jsonx.JsonElement.createString(surfaceId))
    createSurface.setElement("catalogId", jsonx.JsonElement.createString(CATALOG_ID))
    createSurface.setElement("theme", theme)
    createSurface.setElement("sendDataModel", jsonx.JsonElement.createBoolean(true))
    result.push(envelope("createSurface", createSurface))

    // Root with empty children first.
    const rootEmpty: jsonx.JsonElement = componentNode("root", "Column")
    rootEmpty.setElement("children", jsonx.JsonElement.createArray(new Array<jsonx.JsonElement>()))
    rootEmpty.setElement("justify", jsonx.JsonElement.createString("start"))
    rootEmpty.setElement("align", jsonx.JsonElement.createString("stretch"))
    result.push(updateComponents(surfaceId, [rootEmpty]))

    // Children BEFORE parent (parser rule: children must be defined before or in the same message).
    const warning: jsonx.JsonElement = componentNode("stub_warning", "Text")
    warning.setElement("text", jsonx.JsonElement.createString("STUB: Full genui→arkui3 converter is TODO. Raw LLM response below."))
    warning.setElement("variant", jsonx.JsonElement.createString("caption"))
    const body: jsonx.JsonElement = componentNode("stub_body", "Text")
    body.setElement("text", jsonx.JsonElement.createString(raw))
    body.setElement("variant", jsonx.JsonElement.createString("body"))
    const rootFull: jsonx.JsonElement = componentNode("root", "Column")
    rootFull.setElement("children", jsonx.JsonElement.createArray([
        jsonx.JsonElement.createString("stub_warning"),
        jsonx.JsonElement.createString("stub_body"),
    ]))
    rootFull.setElement("justify", jsonx.JsonElement.createString("start"))
    rootFull.setElement("align", jsonx.JsonElement.createString("stretch"))
    result.push(updateComponents(surfaceId, [warning, body, rootFull]))

    return result
}
