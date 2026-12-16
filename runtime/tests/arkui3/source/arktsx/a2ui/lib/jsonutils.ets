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

import { ComponentCommonOptions, CustomComponentRegistry } from "./types"

export function parseComponentJsonOptions(jsonElement: jsonx.JsonElement, customComponents?: CustomComponentRegistry): ComponentCommonOptions | undefined {
    const componentType = readComponentType(jsonElement)
    if (componentType === undefined || componentType.length === 0) return undefined

    // Use registry to parse options (includes both built-in and custom)
    if (customComponents !== undefined && customComponents.has(componentType)) {
        return customComponents.parseOptions(componentType, jsonElement)
    }

    console.log(`[jsonutils] no registry for unknown type "${componentType}"`)
    return undefined
}

export function readComponentType(jsonElement: jsonx.JsonElement): string | undefined {
    if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
        return undefined
    }

    return jsonElement.tryGetElement("component")?.tryAsString()
}
