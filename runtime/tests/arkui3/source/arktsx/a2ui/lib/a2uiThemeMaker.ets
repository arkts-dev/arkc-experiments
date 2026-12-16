/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License")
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

import { memo } from 'arkui.incremental.runtime.annotations'
import {
    contextLocal,
    contextLocalScope,
    contextLocalValue,
    memoize,
} from "arkui.incremental.runtime"
import {
    AmbientTheme,
    Color,
    extendedRolesFor,
    FontFamily,
    Colors,
    isUsableSource,
    PaletteModel,
    ThemeBrightness,
    ThemeTriplet,
    Typography,
    Theme,
    ThemeDescription,
    StyleBuilder,
    Shapes,
    ThemeStylesBuildersBase,
    textOptions,
    withTheme,
    AmbientThemeState,
} from "arktsx.ui"
import {
    FontStyle,
} from "arktsx.graphics"
import { readFileSync, } from 'arktsx.io'
import {
    A2UIThemeStylesBuilders
} from "./a2uiTheme"
import {
    CatalogComponentCommonOptions,
    DynamicParser,
    DynamicString,
    UseA2UIStyle,
} from "./types"
import {
    ThemeJSON,
    ThemeColors,
    ThemeTypography,
    ThemeSpacing,
    ThemeBorders,
    ThemeShadows,
    ThemeTransitions,
} from "./a2uiThemeDescription"
import { currentDynamicValueResolver } from "./state"

// TODO: move to arktsx.io
namespace path {
    export function basename(path: string, ext?: string): string {
        const lastSlash = path.lastIndexOf('/')
        let basename = lastSlash >= 0 ? path.substring(lastSlash + 1) : path
        if (ext !== undefined && ext.length > 0)
            basename = basename.substring(0, basename.length - ext.length)
        return basename
    }
}


export class ThemeCSSParser {
    static from(url: string): ThemeJSON {
        const css = readFileSync(url)
        const themeName = path.basename(url, '.css')
        return new ThemeCSSParser().parse(css, themeName)
    }
    /**
     * Parse A2UI CSS file and extract theme variables
     */
    parse(cssContent: string, themeName?: string): ThemeJSON {
        const variables = this.extractCSSVariables(cssContent)
        return this.buildThemeJSON(variables, themeName ?? 'Untitled Theme')
    }

    /**
     * Extract all --a2ui-* CSS custom properties
     */
    private extractCSSVariables(css: string): Map<string, string> {
        const regex = new RegExp('--a2ui-([\\w-]+):\\s*([^;]+)', 'g')
        const variables = new Map<string, string>()
        while (true) {
            const match = regex.exec(css)
            if (match == undefined) break
            variables.set(match[1]!, match[2]!.trim())
        }
        return variables
    }

    /**
     * Get variable value or default
     */
    private getVar(vars: Map<string, string>, key: string, defaultValue: string = ''): string {
        return vars.get(key) ?? defaultValue
    }

    /**
     * Convert CSS variables to structured theme JSON
     */
    private buildThemeJSON(variables: Map<string, string>, name: string): ThemeJSON {
        return {
            name,
            colors: this.buildColors(variables),
            typography: this.buildTypography(variables),
            spacing: this.buildSpacing(variables),
            borders: this.buildBorders(variables),
            shadows: this.buildShadows(variables),
            transitions: this.buildTransitions(variables)
        }
    }

    private buildColors(vars: Map<string, string>): ThemeColors {
        return {
            primary: this.getVar(vars, 'primary-color', '#000000'),
            primaryVariant: this.getVar(vars, 'primary-variant', '#333333'),
            secondary: this.getVar(vars, 'secondary-color', '#000000'),
            secondaryVariant: this.getVar(vars, 'secondary-variant', '#666666'),
            success: this.getVar(vars, 'success-color', '#4caf50'),
            warning: this.getVar(vars, 'warning-color', '#ff9800'),
            error: this.getVar(vars, 'error-color', '#f44336'),
            info: this.getVar(vars, 'info-color', '#2196f3'),
            text: {
                onPrimary: this.getVar(vars, 'text-primary', '#FFFFFF'),
                onSecondary: this.getVar(vars, 'text-secondary', '#333333'),
                onBackground: this.getVar(vars, 'text-background', '#666666'),
                disabled: this.getVar(vars, 'text-disabled', '#999999'),
            },
            background: {
                primary: this.getVar(vars, 'bg-primary', '#ffffff'),
                secondary: this.getVar(vars, 'bg-secondary', '#f5f5f5'),
                surface: this.getVar(vars, 'bg-surface', '#eeeeee'),
                disabled: this.getVar(vars, 'bg-disabled', 'rgba(76,175,80,0.1)')
            },
            border: {
                primary: this.getVar(vars, 'border-primary', 'rgba(0,0,0,0)'),
                pressed: this.getVar(vars, 'border-pressed', 'rgba(0,0,0,0.3)'),
                hover: this.getVar(vars, 'border-hover', 'rgba(0,0,0,0.2)'),
                focus: this.getVar(vars, 'border-focus', '#000000')
            }
        }
    }

    private buildTypography(vars: Map<string, string>): ThemeTypography {
        return {
            fontFamily: this.getVar(vars, 'font-family', 'system-ui, sans-serif'),
            fontSize: {
                h1: this.getVar(vars, 'font-size-h1', '1.2rem'),
                h2: this.getVar(vars, 'font-size-h2', '1.2rem'),
                h3: this.getVar(vars, 'font-size-h3', '1.2rem'),
                h4: this.getVar(vars, 'font-size-h4', '1.2rem'),
                h5: this.getVar(vars, 'font-size-h5', '1.2rem'),
                body: this.getVar(vars, 'font-size-body', '1.2rem'),
                caption: this.getVar(vars, 'font-size-caption', '1.2rem'),
                button: this.getVar(vars, 'font-size-button', '1rem')
            },
            fontWeight: {
                h1: this.getVar(vars, 'font-weight-h1', '400'),
                h2: this.getVar(vars, 'font-weight-h2', '400'),
                h3: this.getVar(vars, 'font-weight-h3', '400'),
                h4: this.getVar(vars, 'font-weight-h4', '400'),
                h5: this.getVar(vars, 'font-weight-h5', '400'),
                body: this.getVar(vars, 'font-weight-body', '400'),
                caption: this.getVar(vars, 'font-weight-caption', '400'),
                button: this.getVar(vars, 'font-weight-button', '400')
            },
            lineHeight: {
                h1: this.getVar(vars, 'line-height-h1', '1.4'),
                h2: this.getVar(vars, 'line-height-h2', '1.4'),
                h3: this.getVar(vars, 'line-height-h3', '1.4'),
                h4: this.getVar(vars, 'line-height-h4', '1.4'),
                h5: this.getVar(vars, 'line-height-h5', '1.4'),
                body: this.getVar(vars, 'line-height-body', '1.4'),
                caption: this.getVar(vars, 'line-height-caption', '1.4'),
                button: this.getVar(vars, 'line-height-button', '1.4')
            },
            letterSpacing: {
                h1: this.getVar(vars, 'letter-spacing-h1', '1'),
                h2: this.getVar(vars, 'letter-spacing-h2', '1'),
                h3: this.getVar(vars, 'letter-spacing-h3', '1'),
                h4: this.getVar(vars, 'letter-spacing-h4', '1'),
                h5: this.getVar(vars, 'letter-spacing-h5', '1'),
                body: this.getVar(vars, 'letter-spacing-body', '1'),
                caption: this.getVar(vars, 'letter-spacing-caption', '1'),
                button: this.getVar(vars, 'letter-spacing-button', '1')
            }
        }
    }

    private buildSpacing(vars: Map<string, string>): ThemeSpacing {
        return {
            xs: this.getVar(vars, 'spacing-xs', '4px'),
            sm: this.getVar(vars, 'spacing-sm', '8px'),
            md: this.getVar(vars, 'spacing-md', '12px'),
            lg: this.getVar(vars, 'spacing-lg', '16px'),
            xl: this.getVar(vars, 'spacing-xl', '24px'),
            xxl: this.getVar(vars, 'spacing-xxl', '32px'),
            textMargin: this.getVar(vars, 'spacing-text-margin', '8px'),
            cardPadding: this.getVar(vars, 'spacing-card-padding', '24px'),
            buttonPadding: this.getVar(vars, 'spacing-button-padding', '8px 16px'),
            inputPadding: this.getVar(vars, 'spacing-input-padding', '8px 12px')
        }
    }

    private buildBorders(vars: Map<string, string>): ThemeBorders {
        return {
            radius: {
                xs: this.getVar(vars, 'radius-xs', '0px'),
                sm: this.getVar(vars, 'radius-sm', '0px'),
                md: this.getVar(vars, 'radius-md', '0px'),
                lg: this.getVar(vars, 'radius-lg', '0px'),
                xl: this.getVar(vars, 'radius-xl', '0px'),
                xxl: this.getVar(vars, 'radius-xxl', '0px'),
                full: this.getVar(vars, 'radius-full', '0px'),
                card: this.getVar(vars, 'radius-card', '0px'),
            },
            width: {
                thin: this.getVar(vars, 'border-width-thin', '1px'),
                medium: this.getVar(vars, 'border-width-medium', '2px'),
                thick: this.getVar(vars, 'border-width-thick', '3px')
            }
        }
    }

    private buildShadows(vars: Map<string, string>): ThemeShadows {
        return {
            xs: this.getVar(vars, 'shadow-xs', 'none'),
            sm: this.getVar(vars, 'shadow-sm', 'none'),
            md: this.getVar(vars, 'shadow-md', 'none'),
            lg: this.getVar(vars, 'shadow-lg', 'none'),
            xl: this.getVar(vars, 'shadow-xl', 'none'),
            xxl: this.getVar(vars, 'shadow-xxl', 'none')
        }
    }

    private buildTransitions(vars: Map<string, string>): ThemeTransitions {
        return {
            duration: {
                fast: this.getVar(vars, 'duration-fast', '150ms'),
                base: this.getVar(vars, 'duration-base', '250ms'),
                slow: this.getVar(vars, 'duration-slow', '350ms')
            },
            easing: {
                linear: this.getVar(vars, 'easing-linear', 'linear'),
                ease: this.getVar(vars, 'easing-ease', 'ease'),
                easeIn: this.getVar(vars, 'easing-ease-in', 'ease-in'),
                easeOut: this.getVar(vars, 'easing-ease-out', 'ease-out'),
                easeInOut: this.getVar(vars, 'easing-ease-in-out', 'ease-in-out')
            }
        }
    }
}
/**
 * Type-safe JSON value wrapper for ArkTS
 * Avoids bracket notation and provides type-safe access
 */
class JSONData {
    private data: Map<string, JSONValue> = new Map<string, JSONValue>()

    set(key: string, value: JSONValue): void {
        this.data.set(key, value)
    }

    get(key: string): JSONValue | undefined {
        return this.data.get(key)
    }

    has(key: string): boolean {
        return this.data.has(key)
    }

    getString(key: string, defaultValue: string): string {
        const value = this.data.get(key)
        if (value !== undefined) {
            const strValue = `${value}`
            // Check if it's an object representation
            if (strValue.length >= 7 && strValue.substring(0, 7) === '[object') {
                return defaultValue
            }
            return strValue
        }
        return defaultValue
    }

    getNumber(key: string, defaultValue: number): number {
        const value = this.data.get(key)
        if (value !== undefined && value instanceof number) {
            return value
        }
        return defaultValue
    }

    getObject(key: string): JSONData {
        const value = this.data.get(key)
        // Positive instanceof: `!(value instanceof Array)` was a dead check (the
        // checker proves it always false for this union), so array values fell
        // through to the cast below and crashed with ClassCastError at runtime.
        if (value instanceof JSONData) {
            return value
        }
        return new JSONData()
    }

    getArray(key: string): JSONValue[] {
        const value = this.data.get(key)
        // Array.isArray, not instanceof Array: the latter never matches ArkTS
        // arrays here, which made this method always return [].
        if (Array.isArray(value)) {
            // @SuppressWarnings("unchecked-cast")
            return value as JSONValue[]
        }
        return []
    }
}

type JSONValue = string | number | boolean | JSONData | JSONValue[] | undefined

/**
 * Simple JSON Parser for ArkTS
 * Handles basic JSON structures for theme parsing
 */
class JSONParserImpl {
    private json: string
    private index: int = 0

    constructor(json: string) {
        this.json = json
    }

    parse(): JSONData {
        this.skipWhitespace()
        const value = this.readValue()
        // Positive instanceof: a top-level JSON array used to pass the dead
        // `!(value instanceof Array)` check and get mis-cast to JSONData
        // (ClassCastError); anything but an object is wrapped as {'root': value}.
        if (value instanceof JSONData) {
            return value
        }
        const result = new JSONData()
        result.set('root', value)
        return result
    }

    private skipWhitespace(): void {
        while (this.index < this.json.length) {
            const c = this.json.charAt(this.index).toString()
            if (c == ' ' || c == '\n' || c == '\r' || c == '\t') {
                this.index++
            } else {
                break
            }
        }
    }

    private readValue(): JSONValue {
        this.skipWhitespace()
        if (this.index >= this.json.length) {
            throw new Error('Unexpected end of JSON')
        }

        const c = this.json.charAt(this.index).toString()
        if (c === '{') {
            return this.readObject()
        } else if (c === '[') {
            return this.readArray()
        } else if (c === '"') {
            return this.readString()
        } else if (c === 't' || c === 'f') {
            return this.readBoolean()
        } else if (c === 'n') {
            return this.readNull()
        } else if (c === '-' || (c >= '0' && c <= '9')) {
            return this.readNumber()
        }
        throw new Error('Unexpected character: ' + c)
    }

    private readObject(): JSONData {
        this.index++ // skip '{'
        const obj = new JSONData()

        this.skipWhitespace()
        if (this.index < this.json.length && this.json.charAt(this.index).toString() === '}') {
            this.index++
            return obj
        }

        while (this.index < this.json.length) {
            this.skipWhitespace()
            const key = this.readString()

            this.skipWhitespace()
            if (this.index < this.json.length && this.json.charAt(this.index).toString() === ':') {
                this.index++
            } else {
                throw new Error('Expected : in object')
            }

            const value = this.readValue()
            obj.set(key, value)

            this.skipWhitespace()
            if (this.index < this.json.length) {
                const next = this.json.charAt(this.index).toString()
                if (next === '}') {
                    this.index++
                    break
                } else if (next === ',') {
                    this.index++
                } else {
                    throw new Error('Expected , or } in object')
                }
            }
        }
        return obj
    }

    private readArray(): JSONValue[] {
        this.index++ // skip '['
        const arr: JSONValue[] = []

        this.skipWhitespace()
        if (this.index < this.json.length && this.json.charAt(this.index).toString() === ']') {
            this.index++
            return arr
        }

        while (this.index < this.json.length) {
            arr.push(this.readValue())

            this.skipWhitespace()
            if (this.index < this.json.length) {
                const next = this.json.charAt(this.index).toString()
                if (next === ']') {
                    this.index++
                    break
                } else if (next === ',') {
                    this.index++
                } else {
                    throw new Error('Expected , or ] in array')
                }
            }
        }
        return arr
    }

    private readString(): string {
        this.index++ // skip opening '"'
        const start = this.index

        while (this.index < this.json.length) {
            const code = this.json.charCodeAt(this.index)
            if (code === 0x22) { // '"'
                const result = this.json.substring(start, this.index)
                this.index++
                return result
            } else if (code === 0x5C) { // '\'
                // Need escape handling — fall back to StringBuilder
                const sb = new StringBuilder(this.json.substring(start, this.index))
                this.index++ // skip the backslash
                // Process the escaped char immediately: a '"' right after a backslash is an
                // escaped quote, NOT the closing quote. Without this, CJK font-family strings
                // like "Noto Sans CJK SC", ... crashed the parser (Expected , or } in object).
                if (this.index < this.json.length) {
                    const first = this.json.charCodeAt(this.index)
                    if (first === 0x6E) sb.append('\n')
                    else if (first === 0x74) sb.append('\t')
                    else if (first === 0x72) sb.append('\r')
                    else if (first === 0x5C) sb.append('\\')
                    else if (first === 0x22) sb.append('"')
                    else if (first === 0x2F) sb.append('/')
                    else sb.append(this.json.charAt(this.index).toString())
                    this.index++
                }
                while (this.index < this.json.length) {
                    const c = this.json.charCodeAt(this.index)
                    if (c === 0x22) { // closing '"'
                        this.index++
                        return sb.toString()
                    } else if (c === 0x5C) { // '\'
                        this.index++
                        if (this.index < this.json.length) {
                            const esc = this.json.charCodeAt(this.index)
                            if (esc === 0x6E) sb.append('\n')       // n
                            else if (esc === 0x74) sb.append('\t')  // t
                            else if (esc === 0x72) sb.append('\r')  // r
                            else if (esc === 0x5C) sb.append('\\')  // \
                            else if (esc === 0x22) sb.append('"')   // "
                            else sb.append(this.json.charAt(this.index).toString())
                            this.index++
                        }
                    } else {
                        sb.append(this.json.charAt(this.index).toString())
                        this.index++
                    }
                }
                throw new Error('Unterminated string')
            } else {
                this.index++
            }
        }
        throw new Error('Unterminated string')
    }

    private readNumber(): number {
        const start = this.index
        if (this.json.charAt(this.index).toString() === '-') {
            this.index++
        }

        while (this.index < this.json.length) {
            const c = this.json.charAt(this.index).toString()
            if (c >= '0' && c <= '9' || c === '.' || c === 'e' || c === 'E' || c === '+' || c === '-') {
                this.index++
            } else {
                break
            }
        }

        const numStr = this.json.substring(start, this.index)
        return parseFloat(numStr)
    }

    private readBoolean(): boolean {
        if (this.json.substring(this.index, this.index + 4) === 'true') {
            this.index += 4
            return true
        } else if (this.json.substring(this.index, this.index + 5) === 'false') {
            this.index += 5
            return false
        }
        throw new Error('Invalid boolean value')
    }

    private readNull(): undefined {
        if (this.json.substring(this.index, this.index + 4) === 'null') {
            this.index += 4
            return undefined
        }
        throw new Error('Invalid null value')
    }
}

/**
 * Parser for JSON theme strings
 * Supports both direct ThemeJSON format and a2uiTheme wrapper format
 */
export class ThemeJSONParser {
    static parse(jsonString: string, defaultJsonTheme?: string): ThemeJSON {
        const parser = new JSONParserImpl(jsonString)
        const root = parser.parse()

        // Parse default theme if provided
        let defaultData: JSONData | undefined = undefined
        if (defaultJsonTheme !== undefined) {
            const defaultParser = new JSONParserImpl(defaultJsonTheme)
            defaultData = defaultParser.parse()
        }

        // Check if it has a2uiTheme wrapper
        if (root.has('a2uiTheme')) {
            const themeData = root.getObject('a2uiTheme')
            return parseA2UITheme(themeData, defaultData)
        }

        // Direct ThemeJSON format
        return parseDirectTheme(root, defaultData)
    }

    /**
     * Parse JSON string and create a Theme object directly
     */
    static parseToTheme(jsonString: string, builders: Array<StyleBuilder> = ThemeStylesBuilders): Theme {
        const themeJSON = ThemeJSONParser.parse(jsonString)
        return ThemeMaker.make(themeJSON, builders)
    }
}

/**
 * Merge two JsonElement objects.
 * Child values override parent values for the same keys.
 * Objects are merged recursively, arrays are replaced (not concatenated).
 *
 * @param parent - The parent JsonElement (defaults)
 * @param child - The child JsonElement (overrides)
 * @returns A new JsonElement with merged values
 */
export function mergeJsonElements(parent: jsonx.JsonElement, child: jsonx.JsonElement): jsonx.JsonElement {
    // If child is undefined/null, return parent
    if (child.jsonType === jsonx.JsonType.JsonUndefined || child.jsonType === jsonx.JsonType.JsonNull) {
        return new jsonx.JsonElement(parent)
    }

    // If parent is undefined/null, return child
    if (parent.jsonType === jsonx.JsonType.JsonUndefined || parent.jsonType === jsonx.JsonType.JsonNull) {
        return new jsonx.JsonElement(child)
    }

    // If both are objects, merge recursively
    if (parent.jsonType === jsonx.JsonType.JsonObject && child.jsonType === jsonx.JsonType.JsonObject) {
        const merged = new jsonx.JsonElement({})

        // Copy all parent values first
        const parentIterator = parent.$_iterator()
        let parentResult = parentIterator.next()
        while (!parentResult.done) {
            const entry = parentResult.value
            if (entry !== undefined) {
                const key = entry[0]
                const parentValue = entry[1]
                merged.setElement(key, new jsonx.JsonElement(parentValue))
            }
            parentResult = parentIterator.next()
        }

        // Override with child values (or merge recursively if both are objects)
        const childIterator = child.$_iterator()
        let childResult = childIterator.next()
        while (!childResult.done) {
            const entry = childResult.value
            if (entry !== undefined) {
                const key = entry[0]
                const childValue = entry[1]
                // Check if parent also has this key and both are objects
                const existingValue = merged.tryGetElement(key)
                if (existingValue !== undefined &&
                    existingValue.jsonType === jsonx.JsonType.JsonObject &&
                    childValue.jsonType === jsonx.JsonType.JsonObject) {
                    // Recursively merge nested objects
                    merged.setElement(key, mergeJsonElements(existingValue, childValue))
                } else {
                    // Override with child value
                    merged.setElement(key, new jsonx.JsonElement(childValue))
                }
            }
            childResult = childIterator.next()
        }

        return merged
    }

    // For non-object types, child overrides parent
    return new jsonx.JsonElement(child)
}

// Helper functions for theme parsing (standalone to avoid 'this' issues)
function parseA2UITheme(data: JSONData, defaultData?: JSONData): ThemeJSON {
    const colors = data.getObject('colors')
    const typography = data.getObject('typography')
    const spacing = data.getObject('spacing')
    const borders = data.getObject('borders')
    const shadows = data.getObject('shadows')
    const transitions = data.getObject('transitions')

    // Get default sub-data if available
    const defaultColors = defaultData !== undefined ? defaultData.getObject('colors') : undefined
    const defaultTypography = defaultData !== undefined ? defaultData.getObject('typography') : undefined
    const defaultSpacing = defaultData !== undefined ? defaultData.getObject('spacing') : undefined
    const defaultBorders = defaultData !== undefined ? defaultData.getObject('borders') : undefined
    const defaultShadows = defaultData !== undefined ? defaultData.getObject('shadows') : undefined
    const defaultTransitions = defaultData !== undefined ? defaultData.getObject('transitions') : undefined

    return {
        name: 'A2UI Theme',
        colors: parseThemeColors(colors, defaultColors),
        typography: parseThemeTypography(typography, defaultTypography),
        spacing: parseThemeSpacing(spacing, defaultSpacing),
        borders: parseThemeBorders(borders, defaultBorders),
        shadows: parseThemeShadows(shadows, defaultShadows),
        transitions: parseThemeTransitions(transitions, defaultTransitions)
    }
}

function parseDirectTheme(data: JSONData, defaultData?: JSONData): ThemeJSON {
    // Get default sub-data if available
    const defaultColors = defaultData !== undefined ? defaultData.getObject('colors') : undefined
    const defaultTypography = defaultData !== undefined ? defaultData.getObject('typography') : undefined
    const defaultSpacing = defaultData !== undefined ? defaultData.getObject('spacing') : undefined
    const defaultBorders = defaultData !== undefined ? defaultData.getObject('borders') : undefined
    const defaultShadows = defaultData !== undefined ? defaultData.getObject('shadows') : undefined
    const defaultTransitions = defaultData !== undefined ? defaultData.getObject('transitions') : undefined

    const colors = parseThemeColors(data.getObject('colors'), defaultColors)
    // A2UI createSurface.theme is a flat shorthand ({primaryColor, iconUrl,
    // agentDisplayName}) rather than the full ThemeJSON shape. Honor primaryColor
    // so a plain color request isn't dropped to the parser's black default —
    // which also silently made the on-primary text black-on-black.
    const primaryColor = data.getString('primaryColor', '__NOT_A_STRING__')
    if (primaryColor !== '__NOT_A_STRING__') {
        colors.primary = primaryColor
    }
    // The triplet extension. Absent from a surface that only names colours, so
    // the old path stays byte-identical for every existing sender.
    const colorModel = data.getString('colorModel', '')
    const brightness = data.getString('brightness', '')
    return {
        name: data.getString('name', 'Default Theme'),
        description: data.getString('description', ''),
        version: data.getString('version', ''),
        colors: colors,
        colorModel: colorModel.length > 0 ? colorModel : undefined,
        brightness: brightness.length > 0 ? brightness : undefined,
        typography: parseThemeTypography(data.getObject('typography'), defaultTypography),
        spacing: parseThemeSpacing(data.getObject('spacing'), defaultSpacing),
        borders: parseThemeBorders(data.getObject('borders'), defaultBorders),
        shadows: parseThemeShadows(data.getObject('shadows'), defaultShadows),
        transitions: parseThemeTransitions(data.getObject('transitions'), defaultTransitions)
    }
}

function parseThemeColors(data: JSONData, defaultData?: JSONData): ThemeColors {
    const text = data.getObject('text')
    const background = data.getObject('background')
    const border = data.getObject('border')
    const defaultText = defaultData !== undefined ? defaultData.getObject('text') : undefined
    const defaultBackground = defaultData !== undefined ? defaultData.getObject('background') : undefined
    const defaultBorder = defaultData !== undefined ? defaultData.getObject('border') : undefined

    // Helper to get default from defaultData
    const getDefault = (key: string, fallback: string): string => {
        if (defaultData === undefined) {
            return fallback
        }
        return defaultData.getString(key, fallback)
    }

    // Helper to get text default
    const getTextDefault = (key: string, fallback: string): string => {
        if (defaultText === undefined) {
            return fallback
        }
        return defaultText.getString(key, fallback)
    }

    // Helper to get background default
    const getBackgroundDefault = (key: string, fallback: string): string => {
        if (defaultBackground === undefined) {
            return fallback
        }
        return defaultBackground.getString(key, fallback)
    }

    // Helper to get border default
    const getBorderDefault = (key: string, fallback: string): string => {
        if (defaultBorder === undefined) {
            return fallback
        }
        return defaultBorder.getString(key, fallback)
    }

    // Handle both direct format (string) and wrapper format (object with default/variant)
    let primaryVal = '#000000'
    let primaryVariantVal = '#333333'
    let secondaryVal = '#000000'
    let secondaryVariantVal = '#666666'

    // Try to get primary as string first (direct format)
    // Note: In wrapper format, primary is an object, so getString will return default
    const primaryStr = data.getString('primary', '__NOT_A_STRING__')
    if (primaryStr !== '__NOT_A_STRING__') {
        primaryVal = primaryStr
        primaryVariantVal = data.getString('primaryVariant', getDefault('primaryVariant', '#333333'))
    } else {
        // Wrapper format - primary is an object with default/variant
        const primary = data.getObject('primary')
        primaryVal = primary.getString('default', getDefault('primary', '#000000'))
        primaryVariantVal = primary.getString('variant', getDefault('primaryVariant', '#333333'))
    }

    // Try to get secondary as string first (direct format)
    const secondaryStr = data.getString('secondary', '__NOT_A_STRING__')
    if (secondaryStr !== '__NOT_A_STRING__') {
        secondaryVal = secondaryStr
        secondaryVariantVal = data.getString('secondaryVariant', getDefault('secondaryVariant', '#666666'))
    } else {
        // Wrapper format - secondary is an object with default/variant
        const secondary = data.getObject('secondary')
        secondaryVal = secondary.getString('default', getDefault('secondary', '#000000'))
        secondaryVariantVal = secondary.getString('variant', getDefault('secondaryVariant', '#666666'))
    }

    return {
        primary: primaryVal,
        primaryVariant: primaryVariantVal,
        secondary: secondaryVal,
        secondaryVariant: secondaryVariantVal,
        success: data.getString('success', getDefault('success', '#4caf50')),
        warning: data.getString('warning', getDefault('warning', '#ff9800')),
        error: data.getString('error', getDefault('error', '#f44336')),
        info: data.getString('info', getDefault('info', '#2196f3')),
        text: {
            onPrimary: text.getString('onPrimary', text.getString('primary', getTextDefault('primary', '#FFFFFF'))),
            onSecondary: text.getString('onSecondary', text.getString('secondary', getTextDefault('secondary', '#333333'))),
            onBackground: text.getString('onBackground', text.getString('background', getTextDefault('background', '#666666'))),
            disabled: text.getString('disabled', getTextDefault('disabled', '#999999'))
        },
        background: {
            primary: background.getString('primary', getBackgroundDefault('primary', '#ffffff')),
            secondary: background.getString('secondary', getBackgroundDefault('secondary', '#f5f5f5')),
            surface: background.getString('surface', getBackgroundDefault('surface', '#ffffff')),
            disabled: background.getString('disabled', getBackgroundDefault('disabled', '#f0f0f0'))
        },
        border: {
            primary: border.getString('primary', getBorderDefault('primary', '#e0e0e0')),
            pressed: border.getString('pressed', getBorderDefault('pressed', '#cccccc')),
            hover: border.getString('hover', getBorderDefault('hover', '#bbbbbb')),
            focus: border.getString('focus', getBorderDefault('focus', '#2196f3'))
        }
    }
}

function parseThemeTypography(data: JSONData, defaultData?: JSONData): ThemeTypography {
    // Check if using wrapper format (has variants) or direct format
    const hasVariants = data.has('variants')

    // Get default values if available
    const defaultVariants = defaultData !== undefined && defaultData.has('variants') ? defaultData.getObject('variants') : undefined
    const defaultFontSize = defaultData !== undefined ? (defaultData.has('fontSize') ? defaultData.getObject('fontSize') : defaultVariants) : undefined
    const defaultFontWeight = defaultData !== undefined ? (defaultData.has('fontWeight') ? defaultData.getObject('fontWeight') : defaultVariants) : undefined
    const defaultLineHeight = defaultData !== undefined ? (defaultData.has('lineHeight') ? defaultData.getObject('lineHeight') : defaultVariants) : undefined
    const defaultLetterSpacing = defaultData !== undefined ? (defaultData.has('letterSpacing') ? defaultData.getObject('letterSpacing') : defaultVariants) : undefined

    // Helper to get font size default
    const getFontSizeDefault = (key: string, fallback: string): string => {
        if (defaultFontSize === undefined) {
            return fallback
        }
        return defaultFontSize.getString(key, fallback)
    }

    // Helper to get font weight default
    const getFontWeightDefault = (key: string, fallback: string): string => {
        if (defaultFontWeight === undefined) {
            return fallback
        }
        return defaultFontWeight.getString(key, fallback)
    }

    // Helper to get line height default
    const getLineHeightDefault = (key: string, fallback: string): string => {
        if (defaultLineHeight === undefined) {
            return fallback
        }
        return defaultLineHeight.getString(key, fallback)
    }

    // Helper to get letter spacing default
    const getLetterSpacingDefault = (key: string, fallback: string): string => {
        if (defaultLetterSpacing === undefined) {
            return fallback
        }
        return defaultLetterSpacing.getString(key, fallback)
    }

    // Helper to get variant weight default (for wrapper format)
    const getVariantWeightDefault = (key: string, fallback: string): string => {
        if (defaultVariants === undefined) {
            return fallback
        }
        const variantObj = defaultVariants.getObject(key)
        return variantObj.getString('weight', fallback)
    }

    // Helper to get variant line height default (for wrapper format)
    const getVariantLineHeightDefault = (key: string, fallback: number): number => {
        if (defaultVariants === undefined) {
            return fallback
        }
        const variantObj = defaultVariants.getObject(key)
        return variantObj.getNumber('lineHeight', fallback)
    }

    // Helper to get variant letter spacing default (for wrapper format)
    const getVariantLetterSpacingDefault = (key: string, fallback: number): number => {
        if (defaultVariants === undefined) {
            return fallback
        }
        const variantObj = defaultVariants.getObject(key)
        return variantObj.getNumber('letterSpacing', fallback)
    }

    const variants = hasVariants ? data.getObject('variants') : data
    const fontSizeObj = hasVariants ? variants : data.getObject('fontSize')
    const fontWeightObj = hasVariants ? variants : data.getObject('fontWeight')
    const lineHeightObj = hasVariants ? variants : data.getObject('lineHeight')
    const letterSpacingObj = hasVariants ? variants : data.getObject('letterSpacing')

    return {
        fontFamily: data.getString('fontFamily', defaultData !== undefined ? defaultData.getString('fontFamily', 'sans-serif') : 'sans-serif'),
        fontSize: {
            h1: fontSizeObj.getString('h1', getFontSizeDefault('h1', '1.5rem')),
            h2: fontSizeObj.getString('h2', getFontSizeDefault('h2', '1.25rem')),
            h3: fontSizeObj.getString('h3', getFontSizeDefault('h3', '1.17rem')),
            h4: fontSizeObj.getString('h4', getFontSizeDefault('h4', '1rem')),
            h5: fontSizeObj.getString('h5', getFontSizeDefault('h5', '0.875rem')),
            body: fontSizeObj.getString('body', getFontSizeDefault('body', '1rem')),
            caption: fontSizeObj.getString('caption', getFontSizeDefault('caption', '0.75rem')),
            button: fontSizeObj.getString('button', getFontSizeDefault('button', '1rem'))
        },
        fontWeight: {
            h1: hasVariants ? variants.getObject('h1').getString('weight', getVariantWeightDefault('h1', '300')) : fontWeightObj.getString('h1', getFontWeightDefault('h1', '300')),
            h2: hasVariants ? variants.getObject('h2').getString('weight', getVariantWeightDefault('h2', '400')) : fontWeightObj.getString('h2', getFontWeightDefault('h2', '400')),
            h3: hasVariants ? variants.getObject('h3').getString('weight', getVariantWeightDefault('h3', '500')) : fontWeightObj.getString('h3', getFontWeightDefault('h3', '500')),
            h4: hasVariants ? variants.getObject('h4').getString('weight', getVariantWeightDefault('h4', '600')) : fontWeightObj.getString('h4', getFontWeightDefault('h4', '600')),
            h5: hasVariants ? variants.getObject('h5').getString('weight', getVariantWeightDefault('h5', '700')) : fontWeightObj.getString('h5', getFontWeightDefault('h5', '700')),
            body: hasVariants ? variants.getObject('body').getString('weight', getVariantWeightDefault('body', '400')) : fontWeightObj.getString('body', getFontWeightDefault('body', '400')),
            caption: hasVariants ? variants.getObject('caption').getString('weight', getVariantWeightDefault('caption', '400')) : fontWeightObj.getString('caption', getFontWeightDefault('caption', '400')),
            button: hasVariants ? variants.getObject('button').getString('weight', getVariantWeightDefault('button', '400')) : fontWeightObj.getString('button', getFontWeightDefault('button', '400'))
        },
        lineHeight: {
            h1: hasVariants ? variants.getObject('h1').getNumber('lineHeight', getVariantLineHeightDefault('h1', 1.4)).toString() : lineHeightObj.getString('h1', getLineHeightDefault('h1', '1.4')),
            h2: hasVariants ? variants.getObject('h2').getNumber('lineHeight', getVariantLineHeightDefault('h2', 1.4)).toString() : lineHeightObj.getString('h2', getLineHeightDefault('h2', '1.4')),
            h3: hasVariants ? variants.getObject('h3').getNumber('lineHeight', getVariantLineHeightDefault('h3', 1.4)).toString() : lineHeightObj.getString('h3', getLineHeightDefault('h3', '1.4')),
            h4: hasVariants ? variants.getObject('h4').getNumber('lineHeight', getVariantLineHeightDefault('h4', 1.4)).toString() : lineHeightObj.getString('h4', getLineHeightDefault('h4', '1.4')),
            h5: hasVariants ? variants.getObject('h5').getNumber('lineHeight', getVariantLineHeightDefault('h5', 1.4)).toString() : lineHeightObj.getString('h5', getLineHeightDefault('h5', '1.4')),
            body: hasVariants ? variants.getObject('body').getNumber('lineHeight', getVariantLineHeightDefault('body', 1.4)).toString() : lineHeightObj.getString('body', getLineHeightDefault('body', '1.4')),
            caption: hasVariants ? variants.getObject('caption').getNumber('lineHeight', getVariantLineHeightDefault('caption', 1.4)).toString() : lineHeightObj.getString('caption', getLineHeightDefault('caption', '1.4')),
            button: hasVariants ? variants.getObject('button').getNumber('lineHeight', getVariantLineHeightDefault('button', 1.4)).toString() : lineHeightObj.getString('button', getLineHeightDefault('button', '1.4'))
        },
        letterSpacing: {
            h1: hasVariants ? variants.getObject('h1').getNumber('letterSpacing', getVariantLetterSpacingDefault('h1', 0)).toString() : letterSpacingObj.getString('h1', getLetterSpacingDefault('h1', '0')),
            h2: hasVariants ? variants.getObject('h2').getNumber('letterSpacing', getVariantLetterSpacingDefault('h2', 0)).toString() : letterSpacingObj.getString('h2', getLetterSpacingDefault('h2', '0')),
            h3: hasVariants ? variants.getObject('h3').getNumber('letterSpacing', getVariantLetterSpacingDefault('h3', 0)).toString() : letterSpacingObj.getString('h3', getLetterSpacingDefault('h3', '0')),
            h4: hasVariants ? variants.getObject('h4').getNumber('letterSpacing', getVariantLetterSpacingDefault('h4', 0)).toString() : letterSpacingObj.getString('h4', getLetterSpacingDefault('h4', '0')),
            h5: hasVariants ? variants.getObject('h5').getNumber('letterSpacing', getVariantLetterSpacingDefault('h5', 0)).toString() : letterSpacingObj.getString('h5', getLetterSpacingDefault('h5', '0')),
            body: hasVariants ? variants.getObject('body').getNumber('letterSpacing', getVariantLetterSpacingDefault('body', 0)).toString() : letterSpacingObj.getString('body', getLetterSpacingDefault('body', '0')),
            caption: hasVariants ? variants.getObject('caption').getNumber('letterSpacing', getVariantLetterSpacingDefault('caption', 0)).toString() : letterSpacingObj.getString('caption', getLetterSpacingDefault('caption', '0')),
            button: hasVariants ? variants.getObject('button').getNumber('letterSpacing', getVariantLineHeightDefault('button', 0)).toString() : letterSpacingObj.getString('button', getLetterSpacingDefault('button', '0'))
        }
    }
}

function parseThemeSpacing(data: JSONData, defaultData?: JSONData): ThemeSpacing {
    // Get default values if available
    const defaultScale = defaultData !== undefined ? defaultData.getObject('scale') : undefined
    const defaultComponents = defaultData !== undefined ? defaultData.getObject('components') : undefined

    // Helper to get default from scale
    const getScaleDefault = (key: string, fallback: string): string => {
        if (defaultScale === undefined) {
            return fallback
        }
        return defaultScale.getString(key, fallback)
    }

    // Helper to get default from components
    const getComponentDefault = (key: string, fallback: string): string => {
        if (defaultComponents === undefined) {
            return fallback
        }
        return defaultComponents.getString(key, fallback)
    }

    // Helper to get default for direct format
    const getDirectDefault = (key: string, fallback: string): string => {
        if (defaultData === undefined) {
            return fallback
        }
        return defaultData.getString(key, fallback)
    }

    // Check if using wrapper format (has scale/components) or direct format
    const hasScale = data.has('scale')

    if (hasScale) {
        const scale = data.getObject('scale')
        const components = data.getObject('components')
        return {
            xs: scale.getString('xs', getScaleDefault('xs', '4px')),
            sm: scale.getString('sm', getScaleDefault('sm', '8px')),
            md: scale.getString('md', getScaleDefault('md', '12px')),
            lg: scale.getString('lg', getScaleDefault('lg', '16px')),
            xl: scale.getString('xl', getScaleDefault('xl', '24px')),
            xxl: scale.getString('xxl', getScaleDefault('xxl', '32px')),
            textMargin: components.getString('textMargin', getComponentDefault('textMargin', '8px')),
            cardPadding: components.getString('cardPadding', getComponentDefault('cardPadding', '16px')),
            buttonPadding: components.getString('buttonPadding', getComponentDefault('buttonPadding', '8px 16px')),
            inputPadding: components.getString('inputPadding', getComponentDefault('inputPadding', '8px 12px'))
        }
    }

    // Direct format - all properties are at the same level
    return {
        xs: data.getString('xs', getDirectDefault('xs', '4px')),
        sm: data.getString('sm', getDirectDefault('sm', '8px')),
        md: data.getString('md', getDirectDefault('md', '12px')),
        lg: data.getString('lg', getDirectDefault('lg', '16px')),
        xl: data.getString('xl', getDirectDefault('xl', '24px')),
        xxl: data.getString('xxl', getDirectDefault('xxl', '32px')),
        textMargin: data.getString('textMargin', getDirectDefault('textMargin', '8px')),
        cardPadding: data.getString('cardPadding', getDirectDefault('cardPadding', '16px')),
        buttonPadding: data.getString('buttonPadding', getDirectDefault('buttonPadding', '8px 16px')),
        inputPadding: data.getString('inputPadding', getDirectDefault('inputPadding', '8px 12px'))
    }
}

function parseThemeBorders(data: JSONData, defaultData?: JSONData): ThemeBorders {
    const radius = data.getObject('radius')
    const width = data.getObject('width')
    const defaultRadius = defaultData !== undefined ? defaultData.getObject('radius') : undefined
    const defaultWidth = defaultData !== undefined ? defaultData.getObject('width') : undefined

    // Helper to get radius default
    const getRadiusDefault = (key: string, fallback: string): string => {
        if (defaultRadius === undefined) {
            return fallback
        }
        return defaultRadius.getString(key, fallback)
    }

    // Helper to get width default
    const getWidthDefault = (key: string, fallback: string): string => {
        if (defaultWidth === undefined) {
            return fallback
        }
        return defaultWidth.getString(key, fallback)
    }

    return {
        radius: {
            xs: radius.getString('xs', getRadiusDefault('xs', '0px')),
            sm: radius.getString('sm', getRadiusDefault('sm', '2px')),
            md: radius.getString('md', getRadiusDefault('md', '4px')),
            lg: radius.getString('lg', getRadiusDefault('lg', '8px')),
            xl: radius.getString('xl', getRadiusDefault('xl', '12px')),
            xxl: radius.getString('xxl', getRadiusDefault('xxl', '16px')),
            full: radius.getString('full', getRadiusDefault('full', '9999px')),
            card: radius.getString('card', getRadiusDefault('card', '0px'))
        },
        width: {
            thin: width.getString('thin', getWidthDefault('thin', '1px')),
            medium: width.getString('medium', getWidthDefault('medium', '2px')),
            thick: width.getString('thick', getWidthDefault('thick', '3px'))
        }
    }
}

function parseThemeShadows(data: JSONData, defaultData?: JSONData): ThemeShadows {
    // Helper to get default
    const getShadowDefault = (key: string, fallback: string): string => {
        if (defaultData === undefined) {
            return fallback
        }
        return defaultData.getString(key, fallback)
    }

    return {
        xs: data.getString('xs', getShadowDefault('xs', 'none')),
        sm: data.getString('sm', getShadowDefault('sm', '0 1px 2px rgba(0,0,0,0.1)')),
        md: data.getString('md', getShadowDefault('md', '0 4px 6px rgba(0,0,0,0.1)')),
        lg: data.getString('lg', getShadowDefault('lg', '0 10px 15px rgba(0,0,0,0.1)')),
        xl: data.getString('xl', getShadowDefault('xl', '0 20px 25px rgba(0,0,0,0.15)')),
        xxl: data.getString('xxl', getShadowDefault('xxl', '0 25px 50px rgba(0,0,0,0.25)'))
    }
}

function parseThemeTransitions(data: JSONData, defaultData?: JSONData): ThemeTransitions {
    const duration = data.getObject('duration')
    const easing = data.getObject('easing')
    const defaultDuration = defaultData !== undefined ? defaultData.getObject('duration') : undefined
    const defaultEasing = defaultData !== undefined ? defaultData.getObject('easing') : undefined

    // Helper to get duration default
    const getDurationDefault = (key: string, fallback: string): string => {
        if (defaultDuration === undefined) {
            return fallback
        }
        return defaultDuration.getString(key, fallback)
    }

    // Helper to get easing default
    const getEasingDefault = (key: string, fallback: string): string => {
        if (defaultEasing === undefined) {
            return fallback
        }
        return defaultEasing.getString(key, fallback)
    }

    return {
        duration: {
            fast: duration.getString('fast', getDurationDefault('fast', '150ms')),
            base: duration.getString('base', getDurationDefault('base', '250ms')),
            slow: duration.getString('slow', getDurationDefault('slow', '350ms'))
        },
        easing: {
            linear: easing.getString('linear', getEasingDefault('linear', 'linear')),
            ease: easing.getString('ease', getEasingDefault('ease', 'ease')),
            easeIn: easing.getString('easeIn', getEasingDefault('easeIn', 'ease-in')),
            easeOut: easing.getString('easeOut', getEasingDefault('easeOut', 'ease-out')),
            easeInOut: easing.getString('easeInOut', getEasingDefault('easeInOut', 'ease-in-out'))
        }
    }
}

export namespace ThemeMaker {
    /**
     * Builds a [Theme] from an already-resolved colour set, skipping the wire
     * parse but not the mapping — it goes through [extractColors] exactly as the
     * JSON path does, so a theme derived in-process cannot drift from one that
     * arrived over the wire.
     *
     * Typography and shapes keep their defaults: neither is derivable from a
     * primary colour, and the reference scheme does not derive them from one either.
     */
    export function makeFromColors(
        colors: ThemeColors,
        typography: Typography,
        isDark: boolean,
        builders: Array<StyleBuilder> = ThemeStylesBuilders
    ): Theme {
        return new Theme(new ThemeDescription(extractColors(colors), typography), isDark, builders)
    }

    export function make(
        source: ThemeJSON,
        builders: Array<StyleBuilder> = ThemeStylesBuilders,
        defaultFontFamily: FontFamily | undefined = undefined
    ): Theme {
        const shapes = extractShapes(source.borders)
        const typography = extractTypography(source.typography, defaultFontFamily)
        // A surface that named its *selection model* and *brightness* gets its
        // colours derived; the `colors` it sent are only the seed. Everything
        // else — typography, borders, the builders — is the same either way.
        const triplet = tripletOf(source)
        if (triplet !== undefined) {
            const palette = triplet.palette()
            return new Theme(new ThemeDescription(palette.toColors(), typography, shapes), palette.isDark, builders)
        }
        const colors = extractColors(source.colors)
        const dark = (source.description ?? "").includes("isDark")
        const description =  new ThemeDescription(colors, typography, shapes)
        return new Theme(description, dark, builders)
    }
}

/** Maps a wire model name to a [PaletteModel]; unknown names take the default scheme. */
export function paletteModelFor(name: string): PaletteModel {
    switch (name) {
        case 'vibrant': return PaletteModel.M3Vibrant
        case 'expressive': return PaletteModel.M3Expressive
        case 'neutral': return PaletteModel.Neutral
        case 'monochrome': return PaletteModel.Monochrome
        // Includes 'tonal-spot' and anything unrecognised: a surface that
        // misnames its model gets a complete scheme rather than an error, the
        // same way an unknown text role degrades to body.
        default: return PaletteModel.M3TonalSpot
    }
}

/**
 * The triplet a surface asked for, or `undefined` when it named its colours
 * directly. All three parts are required: a seed without a model and a
 * brightness is not enough to derive anything, so it falls back to the
 * hand-written path.
 *
 * A grey seed is refused rather than derived. An achromatic source carries no
 * hue — HSL reports 0 where the reference reports ~209 — so the two systems
 * would produce entirely different palettes from the same colour, and the
 * "primary" a caller asked for would not be the primary they got.
 */
function tripletOf(source: ThemeJSON): ThemeTriplet | undefined {
    const colorModel = source.colorModel
    const brightness = source.brightness
    if (colorModel === undefined || brightness === undefined) return undefined
    const seed = Color.parseSafely(source.colors.primary)
    if (seed === undefined) return undefined
    if (!isUsableSource(seed)) return undefined
    return new ThemeTriplet(
        seed,
        brightness == 'dark' ? ThemeBrightness.Dark : ThemeBrightness.Light,
        paletteModelFor(colorModel))
}

export function extractColors(source: ThemeColors): Colors {
    const parsedPrimary = Color.parseSafely(source.primary) ?? Color.create(0x0A59F7)
    const fallback = Color.create(0x000000)
    const onBg = source.text.onBackground
    const parsedOnBg = Color.parseSafely(onBg)
    const fallbackH = Color.create(0x000000)

    // What the catalog's theme shape actually names.
    const page = Color.parseSafely(source.background.primary) ?? fallback
    const card = Color.parseSafely(source.background.surface) ?? fallback
    const onSurface = parsedOnBg ?? fallbackH
    const hairline = Color.parseSafely(source.border.primary) ?? fallback

    // The catalog names a page, a card, an accent and some text. It has no field
    // for a container, an inverse page, a fixed tone, a dim companion or a veil,
    // and `Colors`' defaults for those are the reference's *light* baseline — so
    // a dark catalog theme used to paint pale lavender containers. They are
    // derived here from what it did name, by the same helper preso's presets use,
    // so a wire theme and a preset of the same colours agree.
    const roles = extendedRolesFor(
        page, card, parsedPrimary,
        Color.parseSafely(source.secondary) ?? parsedPrimary,
        Color.parseSafely(source.text.onPrimary) ?? fallback,
        onSurface, hairline,
        // The wire shape carries no brightness bit of its own; the page decides,
        // exactly as a preset does.
        page.luma < 0.5)

    return Colors.fromPalette(
        // base
        {
            primary: parsedPrimary,
            error: Color.parseSafely(source.error) ?? Color.create(0xFF5D5D),
            disable: Color.parseSafely(source.background.disabled) ?? fallback,
        },
        // bg
        {
            primary: Color.parseSafely(source.background.primary) ?? fallback,
            secondary: Color.parseSafely(source.background.secondary) ?? fallback,
            surface: Color.parseSafely(source.background.surface) ?? fallback,
        },
        // foreground — the emphasis ramp, strongest first. It used to be the same
        // colour four times, which is not a ramp: every level of emphasis on a
        // catalog theme rendered identically.
        {
            button: Color.parseSafely(source.text.onPrimary) ?? fallback,
            level1: roles.emphasis[0],
            level2: roles.emphasis[1],
            level3: roles.emphasis[2],
            level4: roles.emphasis[3],
            select: parsedPrimary,
        },
        // state
        {
            hover: Color.parseSafely(source.primaryVariant) ?? parsedPrimary,
            press: Color.parseSafely(source.secondary) ?? parsedPrimary,
        },
        // special
        {
            rating: Color.create(0xF7CE00),
            success: Color.parseSafely(source.success) ?? Color.create(0x64BB5C),
            info: Color.parseSafely(source.info) ?? Color.create(0x4FB4E3),
            warning: Color.parseSafely(source.warning) ?? Color.create(0xED6F21),
        },
        // text
        {
            h1: onSurface,
            h2: onSurface,
            h3: onSurface,
            h4: onSurface,
            h5: onSurface,
            caption: Color.parseSafely(source.text.disabled) ?? Color.create(0x808080),
            body: parsedOnBg ?? fallbackH,
        },
        roles.container, roles.inverse, roles.fixed, roles.dim, roles.accent, roles.scrim
    )
}

export function extractShapes(source: ThemeBorders): Shapes {
    return new Shapes(
        Shapes.parse(source.radius.xxl),// veryLarge
        Shapes.parse(source.radius.lg),// large
        Shapes.parse(source.radius.md),// medium
        Shapes.parse(source.radius.sm),// small
        Shapes.parse(source.radius.xs),// verySmall
        Shapes.parse(source.radius.card),// rectangle
        Shapes.parse(source.radius.full),// circle
    )
}

const DEFAULT_FONT_SIZE = 10
export function extractTypography(source: ThemeTypography, defaultFontFamily: FontFamily | undefined = undefined): Typography {
    const font = defaultFontFamily ?? FontFamily.Default
    return new Typography(
        font,
        textOptions(
            parseREM(source.fontSize.h1, DEFAULT_FONT_SIZE),
            FontStyle.make(parseWeight(source.fontWeight.h1)),
            font
        ), // h1
        textOptions(
            parseREM(source.fontSize.h2, DEFAULT_FONT_SIZE),
            FontStyle.make(parseWeight(source.fontWeight.h2)),
            font
        ), // h2
        textOptions(
            parseREM(source.fontSize.h3, DEFAULT_FONT_SIZE),
            FontStyle.make(parseWeight(source.fontWeight.h3)),
            font
        ), // h3
        textOptions(
            parseREM(source.fontSize.h4, DEFAULT_FONT_SIZE),
            FontStyle.make(parseWeight(source.fontWeight.h4)),
            font
        ), // h4
        textOptions(
            parseREM(source.fontSize.h5, DEFAULT_FONT_SIZE),
            FontStyle.make(parseWeight(source.fontWeight.h5)),
            font
        ), // h5
        textOptions(
            DEFAULT_FONT_SIZE,
            FontStyle.NORMAL,
            font
        ), // h6
        textOptions(DEFAULT_FONT_SIZE, undefined, font), // subtitle1
        textOptions(DEFAULT_FONT_SIZE * 0.875, undefined, font), // subtitle2
        textOptions(
            parseREM(source.fontSize.body, DEFAULT_FONT_SIZE),
            FontStyle.make(parseWeight(source.fontWeight.body)),
            font
        ), // body1
        textOptions(DEFAULT_FONT_SIZE * 0.875, undefined, font), // body2
        textOptions(parseREM(source.fontSize.button, DEFAULT_FONT_SIZE), FontStyle.make(parseWeight(source.fontWeight.button)), font), // button
        textOptions(
            parseREM(source.fontSize.caption, DEFAULT_FONT_SIZE),
            FontStyle.make(parseWeight(source.fontWeight.caption)),
            font
        ), // caption
        textOptions(undefined, undefined, font), // overline
    )
}

export function parseREM(s: string, defaultFontSize: number): number {
    if (s.endsWith('rem')) {
        return parseFloat(s.replace('rem', '')) * defaultFontSize
    }
    throw new Error("invalid rem size string")
}

export function parseWeight(s: string): int {
    try {
        return parseInt(s.replace('rem', '')).toInt()
    } catch (error) {
        throw new Error("invalid font weight string")
    }
}

export const ThemeStylesBuilders: Array<StyleBuilder> = new Array<StyleBuilder>()
    .concat(ThemeStylesBuildersBase)
    .concat(A2UIThemeStylesBuilders)

export class ThemeOptions extends CatalogComponentCommonOptions {
    constructor() {
        super()
    }
    constructor(id: string) {
        super(id)
    }

    /** Optional: parsed A2UI theme spec (ThemeJSON). */
    theme?: ThemeJSON

    /** Optional: Parse from JSON element following A2UI schema strictly */
    static fromJSON(jsonElement: jsonx.JsonElement): ThemeOptions | undefined {
        const commonOptions = CatalogComponentCommonOptions.fromJSON(jsonElement)
        if (commonOptions === undefined) {
            return undefined
        }
        const options = new ThemeOptions(commonOptions.id)
        // Parsing boundary: convert the raw JSON element into the domain ThemeJSON.
        const themeElem = jsonElement.tryGetElement("theme")
        if (themeElem !== undefined && themeElem.jsonType === jsonx.JsonType.JsonObject) {
            options.theme = ThemeJSONParser.parse(JSON.stringifyJsonElement(themeElem))
        }
        return options
    }
}

/**
 * Theme component: a pure pass-through holder for theme values.
 * Accepts a single child and renders it without any visual wrapper.
 * The `theme` property stores arbitrary JSON theme configuration
 * that can be accessed by descendant components at runtime.
 */
@memo
export function ThemeContainer(
    options: ThemeOptions,
    @memo
    content?: () => void
): void {
    // @SuppressWarnings("implicit-truthiness")
    if (options.theme) {
        withJsonTheme(options.theme!) { content?.() }
    } else {
        content?.()
    }
}

const InternalNameThemeJSONState = "THEME_JSON"

/**
 * Serialize a parsed theme (domain ThemeJSON) into a jsonx.JsonElement.
 * Internal serialization boundary: withJsonTheme stacks themes via the
 * JSON-based context merge (mergeJsonElements) that nested ThemeContainers
 * rely on, so the domain value is converted to a JSON element here.
 */
@memo
function themeToElement(theme: ThemeJSON): jsonx.JsonElement {
    return JSON.parseJsonElement(JSON.stringify(theme))
}

@memo
export function withJsonTheme(
    theme: ThemeJSON,
    @memo()
    content?: () => void
): void {
    const parentJsonTheme = contextLocal<jsonx.JsonElement>(InternalNameThemeJSONState)
    // JSON-themed surfaces inherit the ambient theme's typography font, so an
    // app-configured font stays the default inside surface overlays.
    const inheritedFontFamily: FontFamily | undefined = AmbientThemeState()?.value.typography.base.fontFamily
    contextLocalScope(
        InternalNameThemeJSONState,
        joinThemes(parentJsonTheme?.value, themeToElement(theme)),
        () => { withTheme(localTheme(inheritedFontFamily), () => content?.()) }
    )
}

@memo
function localTheme(inheritedFontFamily: FontFamily | undefined): Theme {
    const jsonStr = JSON.stringifyJsonElement(contextLocalValue<jsonx.JsonElement>(InternalNameThemeJSONState))
    try {
        const parsed = ThemeJSONParser.parse(jsonStr)
        const wire = ThemeMaker.make(parsed, ThemeStylesBuilders, inheritedFontFamily)
        // A triplet says *how to derive a palette* — and nothing about type,
        // shape, spacing or shadow. So for one, all of those come from the theme
        // the surface is being rendered inside.
        //
        // This matters more than it looks. The wire shape fills everything it
        // was not told with the reference's defaults, so a colour-only payload
        // also replaced the host's type scale. On a presentation surface the
        // type scale *is* the design: against a 120/64/32/28/18 board, every
        // heading and every numeral came back at the reference's ~14-24, and a
        // 96px step disc with its 64px numeral rendered as 42 and 28.
        //
        // Why this is detected *semantically* rather than by asking the document
        // which keys it carried: the theme reaches here through `withJsonTheme`'s
        // round trip (`themeToElement` re-serialises the parsed `ThemeJSON`),
        // which materialises every default. By the time a key-presence check
        // could run, "the sender asked for the reference's type scale" and "the
        // sender said nothing about type" are the same 1802 bytes. Only a marker
        // that survives parsing — the triplet — is usable.
        const isTriplet = parsed.colorModel !== undefined && parsed.brightness !== undefined
        if (isTriplet) {
            const ambient = AmbientTheme()
            const description = new ThemeDescription(
                wire.colors,
                ambient.typography,
                ambient.shapes,
                ambient.spacing,
                ambient.padding,
                ambient.shadows,
                ambient.strokes)
            return new Theme(description, wire.isDark, ThemeStylesBuilders)
        }
        return wire
    } catch (e) {
        // Log the exact bytes the parser choked on, to avoid guesswork on theme crashes.
        console.error('[ThemeJSON] parse CRASHED on (' + jsonStr.length.toString() + ' bytes): ' + jsonStr)
        throw e
    }
}

@memo
function joinThemes(parent?: jsonx.JsonElement, child?: jsonx.JsonElement): jsonx.JsonElement {
    return mergeJsonElements(
        parent ?? new jsonx.JsonElement({}),
        child ?? new jsonx.JsonElement({})
    )
}
