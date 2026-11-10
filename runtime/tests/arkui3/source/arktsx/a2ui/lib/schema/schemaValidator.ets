/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

import { SurfaceErrorCode } from "../errors"

/** Result of a schema validation */
export class ValidationResult {
    valid: boolean = true
    warnings: string[] = []
    errors: string[] = []

    addWarning(msg: string): void {
        this.warnings.push(msg)
        this.valid = false
    }

    addError(msg: string): void {
        this.errors.push(msg)
        this.valid = false
    }
}

const VALID_OPERATIONS: string[] = ["createSurface", "updateComponents", "updateDataModel", "deleteSurface", "updateSurfaceTheme"]

// ─── Schema-derived property set ──────────────────────────
//
// These property names are manually extracted from the schema
// files at specification/A2UI/v0_9/ and specification/extended/.
// The set is a curated superset of all A2UI v0.9 component
// property names. To re-sync, add/remove entries here when
// the upstream schema files change.

/**
 * Build the set of known component property names from the
 * schema's component definitions and common types.
 * Returns a Set<string> of all recognized root-level keys.
 * Extended components share common properties with built-in ones.
 */
function buildSchemaPropertyNames(): Set<string> {
    // Start with properties from common_types.json CommonComponent
    const names = new Set<string>([
        // ComponentCommon (common_types.json)
        "id",
        "component",
        "accessibility",

        // CommonStyles (extended_catalog.json $defs.CommonStyles)
        "width", "height", "constraintSize", "margin", "padding",
        "borderRadius", "borderWidth", "borderColor",
        "backgroundColor", "backgroundImage", "backgroundImageSizeWithStyle",
        "linearGradient", "layoutWeight", "flexShrink",
        "shadow", "visibility", "clip",

        // ExtendedComponentCommon (extended_catalog.json)
        "styles", "onClick", "onAppear", "onTick", "intervalMs", "repeat",

        // Component-specific properties from the spec catalog
        // Basic catalog
        "text", "variant", "url", "description", "fit",
        "children", "child",
        "weight", "justify", "align",
        "size",
        // Basic catalog — List/AdaptiveGrid
        "direction",

        // Extended catalog — Text
        "content",
        // Extended catalog — Button
        "label", "action", "enabled",
        // Extended catalog — TextInput
        "placeholder", "maxLength", "type", "onChange",
        // Extended catalog — NavContainer
        "currentIndex",
        // Extended catalog — Tabs/TabContent
        "barPosition", "tabIndex", "scrollable", "vertical",
        "title", "icon", "selectedSrc", "tabType",
        // Extended catalog — Select
        "options", "selected", "value", "onSelect",
        // Extended catalog — Toggle
        "isOn",
        // Extended catalog — Progress
        "total",
        // Extended catalog — Radio
        "checked", "group",
        // Extended catalog — Checkbox/CheckboxGroup
        "select", "selectAll",
        // Extended catalog — List
        "space", "onReachStart", "onReachEnd",
        // Extended catalog — Row/Column
        "itemMargin", "wrap",
        // Extended catalog — Stack
        // (no additional properties beyond common)
        // Extended catalog — Grid
        // (no additional properties beyond common)
        // Extended catalog — Divider
        "strokeWidth",
        // Extended catalog — Web
        // (no additional properties beyond common)
        // Extended catalog — If
        "condition", "childrenIf", "childrenElse",

        // AdaptiveGrid/GridItem (framework extra)
        "minCellWidth", "minCellHeight", "columnsGap", "rowsGap",
        "columnSpan", "rowSpan",

        // Event data passes through as generic
        "customComponentId",
    ])
    return names
}

const KNOWN_PROPERTY_NAMES: Set<string> = buildSchemaPropertyNames()

/**
 * Reset the cached property set so the next validation rebuilds it.
 * Note: the set is populated from a hardcoded list, not from schema
 * file I/O. Edit buildSchemaPropertyNames() to pick up additions.
 * @deprecated No longer needed — the property set is eagerly initialized at module load.
 */
export function reloadSchemaProperties(): void {
    // No-op: KNOWN_PROPERTY_NAMES is now eagerly built from a hardcoded list.
    // There is nothing to reload — edit buildSchemaPropertyNames() and rebuild.
}

/**
 * Get the set of known component types from the schema.
 */
const KNOWN_COMPONENT_TYPES: Set<string> = new Set<string>([
    // Standard catalog (18)
    "Row", "Column", "List",
    "Text", "Image", "Icon", "Divider",
    "Button", "TextField", "CheckBox", "Slider", "DateTimeInput", "ChoicePicker",
    "Card", "Background", "Modal", "Tabs",
    "Video", "AudioPlayer",
    // Extended catalog (21)
    "Stack", "Grid", "Progress", "Toggle", "Radio", "Checkbox", "CheckboxGroup",
    "TextInput", "Select", "NavContainer", "TabContent", "Web", "If",
    // Framework extras
    "Calendar", "Map", "Stocks", "Weather", "ImageMap", "ThemeContainer", "AdaptiveGrid",
    "CardGrid", "CardText",
])

// ─── Validation functions ──────────────────────────────────

/**
 * Validate a parsed A2UI message envelope.
 * Returns error string or empty string if valid.
 */
export function validateMessageEnvelope(jsonElement: jsonx.JsonElement): string {
    if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
        return "Message must be a JSON object"
    }

    // Check version
    const versionElem = jsonElement.tryGetElement("version")
    if (versionElem === undefined || versionElem.jsonType !== jsonx.JsonType.JsonString) {
        return "Message must have a 'version' field"
    }
    const version = versionElem.asString()
    if (version !== "v0.9") {
        return "Unsupported protocol version: " + version
    }

    // Check that exactly one operation key is present
    let foundOp: string = ""
    for (let i = 0; i < VALID_OPERATIONS.length; i++) {
        const op = VALID_OPERATIONS[i]
        const elem = jsonElement.tryGetElement(op)
        if (elem !== undefined) {
            if (foundOp.length > 0) {
                return "Multiple operations in one message"
            }
            foundOp = op
        }
    }

    if (foundOp.length === 0) {
        return "No recognized operation in message"
    }

    // Validate operation-specific fields
    const opElem = jsonElement.tryGetElement(foundOp)
    if (opElem === undefined || opElem.jsonType !== jsonx.JsonType.JsonObject) {
        return "Operation '" + foundOp + "' must be a JSON object"
    }

    // surfaceId is required for all operations
    if (foundOp !== "createSurface") {
        const sidElem = opElem.tryGetElement("surfaceId")
        if (sidElem === undefined || sidElem.jsonType !== jsonx.JsonType.JsonString) {
            return "Operation '" + foundOp + "' must have a 'surfaceId' field"
        }
        const sid = sidElem.asString()
        if (sid.length === 0) {
            return "surfaceId must be non-empty"
        }
    } else {
        const sidElem = opElem.tryGetElement("surfaceId")
        if (sidElem === undefined || sidElem.jsonType !== jsonx.JsonType.JsonString) {
            return "createSurface must have a 'surfaceId' field"
        }
        const sid = sidElem.asString()
        if (sid.length === 0) return "surfaceId must be non-empty"

        const cidElem = opElem.tryGetElement("catalogId")
        if (cidElem === undefined || cidElem.jsonType !== jsonx.JsonType.JsonString) {
            return "createSurface must have a 'catalogId' field"
        }
    }

    return ""
}

/** Check if a component type name is known in any catalog */
export function isKnownComponentType(typeName: string): boolean {
    return KNOWN_COMPONENT_TYPES.has(typeName)
}

/**
 * Validate component properties: check id and component fields exist.
 * Warns about unknown properties based on schema-derived set.
 * Returns a ValidationResult with any warnings/errors.
 */
export function validateComponent(msgType: string, componentJson: jsonx.JsonElement): ValidationResult {
    const result = new ValidationResult()
    if (componentJson.jsonType !== jsonx.JsonType.JsonObject) {
        result.addError("Component must be a JSON object")
        return result
    }

    const idElem = componentJson.tryGetElement("id")
    if (idElem === undefined || idElem.jsonType !== jsonx.JsonType.JsonString) {
        result.addError("Component missing required 'id' field")
        return result
    }
    const id = idElem.asString()
    if (id.length === 0) {
        result.addWarning("Component 'id' is empty")
    }

    const typeElem = componentJson.tryGetElement("component")
    if (typeElem === undefined || typeElem.jsonType !== jsonx.JsonType.JsonString) {
        result.addError("Component missing required 'component' field")
        return result
    }
    const compType = typeElem.asString()

    // Check component type is known (warning only for unknown types)
    if (!isKnownComponentType(compType)) {
        result.addWarning("Unknown component type '" + compType + "'")
    }

    // Check for unknown fields using schema-derived property names (warnings only)
    const known = KNOWN_PROPERTY_NAMES
    for (const entry of componentJson) {
        const key = entry[0]
        const found = known.has(key)
        if (!found && !key.startsWith("_")) {
            result.addWarning("Unknown property '" + key + "' on component '" + id + "'")
        }
    }

    return result
}
