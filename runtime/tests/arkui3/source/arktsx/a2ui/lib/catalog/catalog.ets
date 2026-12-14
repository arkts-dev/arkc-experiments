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

import { CatalogType, EXTENDED_CATALOG_ID, STANDARD_CATALOG_ID } from "../state"
import { CustomComponentRegistry, CustomComponentDescriptor } from "../types"
import { STANDARD_COMPONENT_NAMES, EXTENDED_COMPONENT_NAMES } from "./catalogs"

/** Set of available components for a surface. */
export class Catalog {
    readonly type: CatalogType
    readonly catalogId: string
    readonly componentNames: string[]
    readonly customRegistry: CustomComponentRegistry = new CustomComponentRegistry()

    private constructor(type: CatalogType, catalogId: string, componentNames: string[]) {
        this.type = type
        this.catalogId = catalogId
        this.componentNames = componentNames
    }

    get isExtended(): boolean {
        return this.type === CatalogType.Extended
    }

    /** Create a Standard A2UI catalog with 29 built-in components */
    static basic(): Catalog {
        return new Catalog(CatalogType.Standard, STANDARD_CATALOG_ID, STANDARD_COMPONENT_NAMES)
    }

    /** Create an Extended (HarmonyOS Extension Protocol) catalog with 21 components */
    static extended(): Catalog {
        return new Catalog(CatalogType.Extended, EXTENDED_CATALOG_ID, EXTENDED_COMPONENT_NAMES)
    }

    /** Check if a component type is available in this catalog */
    hasComponent(name: string): boolean {
        return this.componentNames.indexOf(name) >= 0 || this.customRegistry.has(name)
    }

    /** Register a custom component with its render function and JSON parser. */
    addComponent(name: string, descriptor: CustomComponentDescriptor): void {
        this.customRegistry.register(descriptor)
    }
    getCatalogId(): string {
        return this.catalogId
    }

    /** Convert to JSON element */
    toJson(): jsonx.JsonElement {
        const obj = new jsonx.JsonElement()
        obj.setElement("type", jsonx.JsonElement.createString(this.type.valueOf()))
        obj.setElement("catalogId", jsonx.JsonElement.createString(this.catalogId))
        obj.setElement("isExtended", jsonx.JsonElement.createBoolean(this.isExtended))
        return obj
    }
}
