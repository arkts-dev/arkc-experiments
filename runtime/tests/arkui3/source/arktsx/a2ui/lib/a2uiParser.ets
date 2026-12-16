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

import { CustomComponentRegistry, ComponentCommonOptions } from "./types"
import {
    CreateComponentCommand,
    AttachComponentCommand,
    SetChildrenTemplateCommand,
    Command,
    UpdateDynamicStringValueCommand,
    UpdateDynamicNumberValueCommand,
    UpdateDynamicBooleanValueCommand,
    UpdateDynamicStringListValueCommand,
    DeleteDynamicValueCommand
} from "./state"
import { CreateSurfaceCommand, DeleteSurfaceCommand, UpdateSurfaceCommand, UpdateSurfaceThemeCommand, SurfaceCommand } from "./surfaceManager"
import { parseComponentJsonOptions, readComponentType } from "./jsonutils"
import { Parser } from "./parser"
import { ThemeJSONParser } from "./a2uiThemeMaker"
import { ThemeJSON } from "./a2uiThemeDescription"
import { CatalogType, resolveCatalogType } from "./state"

const A2UI_PARSER_DEBUG = false

function debugLog(msg: string): void {
    if (A2UI_PARSER_DEBUG) console.log(msg)
}

export class A2UIParser extends Parser {

    /**
     * Tracks the resolved catalog type ("standard" | "extended") per surfaceId, learned
     * from createSurface commands. Used to pick the matching component registry when
     * parsing updateComponents so that extended-catalog surfaces produce Extended*
     * options and standard-catalog surfaces produce standard options. This keeps
     * parse-time option types consistent with the render-time registry selected in
     * SurfaceManager.createSurface.
     */
    private surfaceCatalogTypes: Map<string, CatalogType> = new Map<string, CatalogType>()

    constructor() {
        super("")
    }

    /** Check if a JSON parsing error indicates incomplete JSON (streaming chunk) */
    private static isIncompleteJsonError(error: Object): boolean {
        const errorStr = String(error)
        // Common JSON parsing errors for incomplete streaming data
        return errorStr.includes("Unexpected character") ||
               errorStr.includes("Unterminated string") ||
               errorStr.includes("at ") // JSON parse errors often include position "at X..X"
    }

    /** Join a base path and a segment, ensuring exactly one '/' separator. */
    private static joinPath(base: string, segment: string): string {
        if (base === '/' || base === '') {
            return '/' + segment
        }
        if (!base.endsWith('/')) {
            base = base + '/'
        }
        return base + segment
    }

    /**
     * Generate commands from components array.
     * Pure parsing logic - does not modify any state.
     * Returns array of commands (possibly empty). Individual components that fail
     * to parse (unknown type, unparseable options, missing id) are skipped via
     * explicit checks so one bad component never prevents the rest from rendering.
     */
    private static parseComponentsToCommands(components: jsonx.JsonElement[], registry?: CustomComponentRegistry): Command[] | undefined {
        const commands: Command[] = []
        const childIds: string[] = []
        const parentIds: string[] = []

        // First pass: create components.
        // Each component is validated explicitly — unknown types and unparseable
        // options cause that single component to be skipped (continue), never
        // aborting the entire batch.
        for (let i = 0; i < components.length; i++) {
            const componentJson = components[i]
            const componentTypeStr = readComponentType(componentJson)
            if (componentTypeStr === undefined || componentTypeStr.length === 0) {
                debugLog(`[A2UIParser] component ${i}: no type found, skipping`)
                continue
            }

            let componentType: string | undefined = undefined
            if (registry !== undefined && registry.has(componentTypeStr)) {
                componentType = componentTypeStr
            } else {
                debugLog(`[A2UIParser] component ${i}: unknown type "${componentTypeStr}", skipping`)
                continue
            }

            // Parse using the active catalog's registry. The caller selects the
            // registry based on the surface's catalog type so that the produced
            // options type matches the renderer that will consume it.
            const options = registry.parseOptions(componentTypeStr, componentJson)
            if (!options) {
                debugLog(`[A2UIParser] component ${i}: "${componentTypeStr}" failed to parse options, skipping`)
                continue
            }
            // ArkTS drops the undefined-narrowing inside the nested loops below,
            // so bind a non-optional alias while the guard still applies.
            const parsedOptions: ComponentCommonOptions = options

            commands.push(new CreateComponentCommand(componentType, parsedOptions))

            // Collect child references
            const childrenElem = componentJson.tryGetElement("children")
            if (childrenElem) {
                if (childrenElem.jsonType === jsonx.JsonType.JsonArray) {
                    const childrenArray = childrenElem.asArray()
                    for (const childElem of childrenArray) {
                        if (childElem.jsonType === jsonx.JsonType.JsonString) {
                            childIds.push(childElem.asString()); parentIds.push(parsedOptions.id)
                        }
                    }
                } else if (childrenElem.jsonType === jsonx.JsonType.JsonObject) {
                    const templateId = childrenElem.tryGetString("componentId")
                    const path = childrenElem.tryGetString("path")
                    // @SuppressWarnings("implicit-truthiness")
                    if (templateId && path) {
                        commands.push(new SetChildrenTemplateCommand(parsedOptions.id, templateId, path))
                    } else {
                        debugLog(`[A2UIParser] component ${i}: illegal children element, skipping children`)
                    }
                }
            }
            const childElem = componentJson.tryGetElement("child")
            if (childElem !== undefined && childElem.jsonType === jsonx.JsonType.JsonString) {
                childIds.push(childElem.asString()); parentIds.push(parsedOptions.id)
            }
        }

        // Second pass: attach children
        for (let i = 0; i < childIds.length; i++) {
            commands.push(new AttachComponentCommand(childIds[i], parentIds[i]))
        }

        return commands
    }

    /**
     * Recursively process a JSON element and generate commands.
     * Helper for parseDataModelValue.
     */
    private static processDataModelValueRecursive(commands: Command[], currentPath: string, elem: jsonx.JsonElement): void {
        switch (elem.jsonType) {
            case jsonx.JsonType.JsonString:
                commands.push(new UpdateDynamicStringValueCommand(currentPath, elem.asString()))
                break
            case jsonx.JsonType.JsonNumber:
                commands.push(new UpdateDynamicNumberValueCommand(currentPath, elem.asDouble()))
                break
            case jsonx.JsonType.JsonTrue:
            case jsonx.JsonType.JsonFalse:
                commands.push(new UpdateDynamicBooleanValueCommand(currentPath, elem.asBoolean()))
                break
            case jsonx.JsonType.JsonNull:
                commands.push(new DeleteDynamicValueCommand(currentPath))
                break
            case jsonx.JsonType.JsonArray:
                const array = elem.asArray()
                commands.push(new UpdateDynamicNumberValueCommand(A2UIParser.joinPath(currentPath, "$$length"), array.length.toDouble()))
                // Handle empty array - nothing to store
                if (array.length === 0) {
                    break
                }
                // Check if all items are strings (optimization for string arrays)
                let allStrings = true
                for (const item of array) {
                    if (item.jsonType !== jsonx.JsonType.JsonString) {
                        allStrings = false
                        break
                    }
                }
                if (allStrings) {
                    const stringArray: string[] = array.map(item => item.asString())
                    commands.push(new UpdateDynamicStringListValueCommand(currentPath, stringArray))
                } else {
                    // Recursively process each array element with index appended to path
                    for (let i = 0; i < array.length; i++) {
                        A2UIParser.processDataModelValueRecursive(commands, A2UIParser.joinPath(currentPath, i.toString()), array[i])
                    }
                }
                break
            case jsonx.JsonType.JsonObject:
                // Recursively process each property
                for (const entry of elem) {
                    A2UIParser.processDataModelValueRecursive(commands, A2UIParser.joinPath(currentPath, entry[0]), entry[1])
                }
                break
            default:
                console.warn(`[A2UIParser] unsupported JSON type at ${currentPath}`)
        }
    }

    /**
     * Generate commands from a data model value at a given path.
     * Pure parsing logic - does not modify any state.
     * Returns array of commands or undefined if parsing fails.
     */
    private static parseDataModelValue(basePath: string, value: jsonx.JsonElement): Command[] | undefined {
        try {
            const commands: Command[] = []

            // Normalize basePath
            let normalizedPath = basePath
            if (normalizedPath === '' || normalizedPath === '/') {
                normalizedPath = '/'
            } else {
                if (!normalizedPath.startsWith('/')) {
                    normalizedPath = '/' + normalizedPath
                }
            }

            // Process the value recursively
            A2UIParser.processDataModelValueRecursive(commands, normalizedPath, value)
            return commands
        } catch (error) {
            console.error("[A2UIParser] Failed to generate data model commands:", error)
            return undefined
        }
    }

    /**
     * Parse a single line of JSONL.
     * Instance method implementing Parser interface.
     * @param suppressIncompleteErrors If true, don't log errors for incomplete JSON (streaming chunks)
     */
    processLine(line: string, streaming?: boolean): boolean {
        try {
            const jsonElement = JSON.parseJsonElement(line)
            return this.processJsonElement(jsonElement)
        } catch (error) {
            if (streaming !== true || !A2UIParser.isIncompleteJsonError(error)) {
                console.error("[A2UIParser] JSON parsing error:", error)
            }
            return false
        }
    }

    processJsonElement(jsonElement: jsonx.JsonElement): boolean {
        this.reset()
        if (jsonElement.jsonType !== jsonx.JsonType.JsonObject) {
            debugLog(`[A2UIParser] processJsonElement: rejected - not JsonObject (type=${jsonElement.jsonType})`)
            return false
        }

        const versionElem = jsonElement.tryGetElement("version")
        if (!versionElem || versionElem.jsonType !== jsonx.JsonType.JsonString) {
            // Log top-level keys to understand what we're receiving
            const keys: string[] = []
            for (const entry of jsonElement) {
                keys.push(entry[0])
            }
            debugLog(`[A2UIParser] processJsonElement: rejected - no version field, keys=[${keys.join(", ")}]`)
            return false
        }
        const version = versionElem.asString()

        // Determine message type by checking presence of fields
        const createSurfaceElem = jsonElement.tryGetElement("createSurface")
        const updateComponentsElem = jsonElement.tryGetElement("updateComponents")
        const deleteSurfaceElem = jsonElement.tryGetElement("deleteSurface")
        const updateDataModelElem = jsonElement.tryGetElement("updateDataModel")
        const updateSurfaceThemeElem = jsonElement.tryGetElement("updateSurfaceTheme")

        debugLog(`[A2UIParser] processJsonElement: version=${version}, has createSurface=${!!createSurfaceElem} updateComponents=${!!updateComponentsElem} deleteSurface=${!!deleteSurfaceElem} updateDataModel=${!!updateDataModelElem}`)
        if (createSurfaceElem !== undefined && createSurfaceElem.jsonType === jsonx.JsonType.JsonObject) {
            const surfaceIdElem = createSurfaceElem.tryGetElement("surfaceId")
            const catalogIdElem = createSurfaceElem.tryGetElement("catalogId")
            if (!surfaceIdElem || surfaceIdElem.jsonType !== jsonx.JsonType.JsonString ||
                !catalogIdElem || catalogIdElem.jsonType !== jsonx.JsonType.JsonString) {
                return false
            }
            const sendDataModelElem = createSurfaceElem.tryGetElement("sendDataModel")
            let sendDataModel: boolean | undefined = undefined
            if (sendDataModelElem !== undefined) {
                const elem = sendDataModelElem
                if (elem.jsonType === jsonx.JsonType.JsonTrue || elem.jsonType === jsonx.JsonType.JsonFalse) {
                    sendDataModel = elem.asBoolean()
                }
            }
            // Theme: only a JSON object is treated as a real surface theme overlay.
            // A string (e.g. "A2UI") or omitted field means "inherit the app theme".
            let theme: ThemeJSON | undefined = undefined
            const themeElem = createSurfaceElem.tryGetElement("theme")
            if (themeElem !== undefined && themeElem.jsonType === jsonx.JsonType.JsonObject) {
                theme = ThemeJSONParser.parse(JSON.stringifyJsonElement(themeElem))
            }
            const cmd = new CreateSurfaceCommand(
                surfaceIdElem.asString(),
                catalogIdElem.asString(),
                sendDataModel,
                theme
            )
            // Remember the catalog type for this surface so subsequent updateComponents
            // parse components with the matching (standard vs extended) registry.
            this.surfaceCatalogTypes.set(surfaceIdElem.asString(), resolveCatalogType(catalogIdElem.asString()))
            this.commandsOutput.push(cmd)
            return true
        } else if (updateComponentsElem !== undefined && updateComponentsElem.jsonType === jsonx.JsonType.JsonObject) {
            const surfaceIdElem = updateComponentsElem.tryGetElement("surfaceId")
            const componentsElem = updateComponentsElem.tryGetElement("components")
            if (!surfaceIdElem || surfaceIdElem.jsonType !== jsonx.JsonType.JsonString ||
                !componentsElem || componentsElem.jsonType !== jsonx.JsonType.JsonArray) {
                debugLog(`[A2UIParser] updateComponents: invalid structure, surfaceId=${!!surfaceIdElem} components=${!!componentsElem}`)
                return false
            }
            const surfaceId = surfaceIdElem.asString()
            const components = componentsElem.asArray()
            debugLog(`[A2UIParser] updateComponents: surface=${surfaceId}, ${components.length} components`)
            // Select the active registry based on this surface's catalog type (learned from
            // createSurface). Defaults to "standard" when unknown, preserving prior behavior.
            const catalogType = this.surfaceCatalogTypes.get(surfaceId) ?? CatalogType.Standard
            const activeRegistry = catalogType === CatalogType.Extended ? this.extendedComponents : this.customComponents
            const commands = A2UIParser.parseComponentsToCommands(components, activeRegistry)
            if (!commands) {
                debugLog(`[A2UIParser] updateComponents: parseComponentsToCommands returned undefined`)
                return false
            }
            debugLog(`[A2UIParser] updateComponents: generated ${commands.length} commands`)
            const cmd = new UpdateSurfaceCommand(surfaceId, commands)
            this.commandsOutput.push(cmd)
            return true
        } else if (deleteSurfaceElem !== undefined && deleteSurfaceElem.jsonType === jsonx.JsonType.JsonObject) {
            const surfaceIdElem = deleteSurfaceElem.tryGetElement("surfaceId")
            if (!surfaceIdElem || surfaceIdElem.jsonType !== jsonx.JsonType.JsonString) {
                return false
            }
            const surfaceId = surfaceIdElem.asString()
            const cmd = new DeleteSurfaceCommand(surfaceId)
            this.surfaceCatalogTypes.delete(surfaceId)
            this.commandsOutput.push(cmd)
            return true
        } else if (updateDataModelElem !== undefined && updateDataModelElem.jsonType === jsonx.JsonType.JsonObject) {
            const surfaceIdElem = updateDataModelElem.tryGetElement("surfaceId")
            if (!surfaceIdElem || surfaceIdElem.jsonType !== jsonx.JsonType.JsonString) {
                return false
            }
            const surfaceId = surfaceIdElem.asString()
            const pathElem = updateDataModelElem.tryGetElement("path")
            let path = "/"
            if (pathElem !== undefined && pathElem.jsonType === jsonx.JsonType.JsonString) {
                path = pathElem.asString()
            }
            const valueElem = updateDataModelElem.tryGetElement("value")
            if (valueElem === undefined) {
                // value omitted - removal of key at path
                const commands: Command[] = [new DeleteDynamicValueCommand(path)]
                const cmd = new UpdateSurfaceCommand(surfaceId, commands)
                this.commandsOutput.push(cmd)
                return true
            }
            const commands = A2UIParser.parseDataModelValue(path, valueElem)
            if (!commands) {
                return false
            }
            const cmd = new UpdateSurfaceCommand(surfaceId, commands)
            this.commandsOutput.push(cmd)
            return true
        } else if (updateSurfaceThemeElem !== undefined && updateSurfaceThemeElem.jsonType === jsonx.JsonType.JsonObject) {
            const surfaceIdElem = updateSurfaceThemeElem.tryGetElement("surfaceId")
            if (!surfaceIdElem || surfaceIdElem.jsonType !== jsonx.JsonType.JsonString) {
                return false
            }
            const surfaceId = surfaceIdElem.asString()
            let theme: ThemeJSON | undefined = undefined
            const themeElem = updateSurfaceThemeElem.tryGetElement("theme")
            if (themeElem !== undefined && themeElem.jsonType === jsonx.JsonType.JsonObject) {
                theme = ThemeJSONParser.parse(JSON.stringifyJsonElement(themeElem))
            }
            const cmd = new UpdateSurfaceThemeCommand(surfaceId, theme)
            this.commandsOutput.push(cmd)
            return true
        } else {
            debugLog(`[A2UIParser] processJsonElement: unknown message type (no matching field)`)
            return false
        }
    }

    reset(): void {
        this.commandsOutput = []
    }
}