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

import * as crypto from 'crypto'
import * as fs from 'fs'
import * as path from 'path'

export interface ResourceConfig {
    inputDir: string              // e.g., "resources"
    outputDir: string             // e.g., "lib/res"
    packageName: string           // e.g., "app.resources"
    defaultLocale: string         // e.g., "default"
    supportedLocales: string[]    // e.g., ["default", "en-US", "zh-CN"]
    force: boolean                // skip cache check, force regeneration
}

export interface StringResource {
    [key: string]: string | StringResource  // Support nested objects
}

export interface RawNode {
    [key: string]: string | RawNode  // leaf = file path string, branch = subdirectory
}

export interface ResourceManifest {
    strings: Record<string, StringResource>
    colors?: Record<string, any>
    bools?: Record<string, boolean>
    numbers?: Record<string, number>
    raw?: RawNode
    drawables?: RawNode
    fonts?: RawNode
}

export interface LocaleData {
    locale: string
    strings: Record<string, string>
}

export interface ThemeData {
    theme: string
    colors: Record<string, string>
}

export class ResourceGenerator {
    private config: ResourceConfig
    private manifest: ResourceManifest = { strings: {} }
    private localeData: LocaleData[] = []
    private themeData: ThemeData[] = []
    private standaloneColors: Record<string, string> = {}

    constructor(config: ResourceConfig) {
        this.config = config
    }

    /**
     * Main entry point - generates all resource files if needed
     */
    async generate(): Promise<void> {
        const fingerprint = this.computeInputFingerprint()

        if (!this.config.force) {
            const cached = this.readCache()
            if (cached !== null && cached === fingerprint) {
                console.log(`[ResourcePlugin] Resources unchanged — skipping generation`)
                return
            }
        }

        if (this.config.force) {
            console.log(`[ResourcePlugin] Force flag set — regenerating`)
        }

        console.log(`[ResourcePlugin] Generating ArkTS resources from JSON...`)

        // Load all resource files
        await this.loadResources()

        // Generate ArkTS resource access code
        await this.generateArkTSResources()

        // Write cache manifest for future skip
        this.writeCache(fingerprint)

        console.log(`[ResourcePlugin] Generated resources.ets - Ready to use!`)
    }

    /**
     * Generate a resources-manifest.txt file: a newline-delimited list of asset
     * file paths relative to the input directory (e.g. "raw/bin/data.bin").
     * Used by the Android AssetLoader to enumerate nested resource files.
     */
    generateManifest(assets?: string[], outputPath?: string): void {
        if (!outputPath) {
            return
        }

        const list = assets && assets.length > 0 ? assets : this.defaultAssetEntries()
        const entries = this.collectManifestEntries(list)

        const outputDir = path.dirname(outputPath)
        if (!fs.existsSync(outputDir)) {
            fs.mkdirSync(outputDir, { recursive: true })
        }
        const content = entries.length > 0 ? entries.join('\n') + '\n' : ''
        fs.writeFileSync(outputPath, content, 'utf-8')
        console.log(`[ResourcePlugin] Generated manifest: ${outputPath} (${entries.length} files)`)
    }

    /**
     * List asset files for the manifest. Each entry in `assets` is a path
     * relative to the input directory: a directory is expanded recursively
     * (entries "<dir>/<relpath>"), a file becomes a single entry. Generated
     * raw.json artifacts are skipped.
     */
    collectManifestEntries(assets: string[]): string[] {
        const entries: string[] = []
        const inputPath = path.join(process.cwd(), this.config.inputDir)

        const walk = (dir: string, prefix: string): string[] => {
            const out: string[] = []
            const items = fs.readdirSync(dir, { withFileTypes: true })
            items.sort((a, b) => a.name.localeCompare(b.name))
            for (const item of items) {
                const full = path.join(dir, item.name)
                const rel = prefix ? `${prefix}/${item.name}` : item.name
                if (item.isDirectory()) {
                    for (const f of walk(full, rel)) {
                        out.push(f)
                    }
                } else if (item.name !== 'raw.json') {
                    out.push(rel)
                }
            }
            return out
        }

        for (const asset of assets) {
            const normalized = asset.replace(/\\/g, '/').replace(/\/+$/, '')
            if (normalized === '' || normalized === '.') {
                for (const f of walk(inputPath, '')) {
                    entries.push(f)
                }
                continue
            }
            const full = path.join(inputPath, ...normalized.split('/'))
            if (!fs.existsSync(full)) {
                continue
            }
            const stat = fs.statSync(full)
            if (stat.isDirectory()) {
                for (const f of walk(full, normalized)) {
                    entries.push(f)
                }
            } else {
                entries.push(normalized)
            }
        }

        return entries
    }

    /**
     * Default manifest asset list: all top-level entries of the input directory.
     */
    private defaultAssetEntries(): string[] {
        const inputPath = path.join(process.cwd(), this.config.inputDir)
        if (!fs.existsSync(inputPath)) {
            return []
        }
        return fs.readdirSync(inputPath).sort()
    }

    /**
     * Compute a fingerprint of all input files (paths + mtimes + sizes).
     * Returns a hash string that changes only when resource files change.
     */
    private computeInputFingerprint(): string {
        const resourcesPath = path.join(process.cwd(), this.config.inputDir)
        if (!fs.existsSync(resourcesPath)) {
            return ''
        }

        const entries: string[] = []
        const walk = (dir: string) => {
            const items = fs.readdirSync(dir)
            for (const name of items.sort()) {
                const fullPath = path.join(dir, name)
                const stat = fs.statSync(fullPath)
                if (stat.isDirectory()) {
                    walk(fullPath)
                } else {
                    const relPath = path.relative(resourcesPath, fullPath)
                    if (relPath === 'raw.json' || relPath.endsWith('/raw.json')) {
                        continue  // generated artifact, not a source file
                    }
                    entries.push(`${relPath}|${stat.mtimeMs}|${stat.size}`)
                }
            }
        }
        walk(resourcesPath)

        const payload = 'warning-directives-v1\n' + entries.join('\n')
        return crypto.createHash('sha256').update(payload).digest('hex')
    }

    /**
     * Read previously cached fingerprint (null if missing or unreadable).
     */
    private readCache(): string | null {
        const cachePath = this.cachePath()
        try {
            if (fs.existsSync(cachePath)) {
                const data = JSON.parse(fs.readFileSync(cachePath, 'utf-8'))
                return data.fingerprint || null
            }
        } catch {
            // Corrupt or missing — treat as no cache
        }
        return null
    }

    /**
     * Write fingerprint to cache file after successful generation.
     */
    private writeCache(fingerprint: string): void {
        const cachePath = this.cachePath()
        const outputDir = path.dirname(cachePath)
        if (!fs.existsSync(outputDir)) {
            fs.mkdirSync(outputDir, { recursive: true })
        }
        fs.writeFileSync(cachePath, JSON.stringify({ fingerprint }, null, 2), 'utf-8')
    }

    /**
     * Path to the cache manifest file inside the output directory.
     */
    private cachePath(): string {
        return path.join(process.cwd(), this.config.outputDir, '.resource-plugin-cache.json')
    }

    /**
     * Load all JSON resource files from input directory
     */
    private async loadResources(): Promise<void> {
        const resourcesPath = path.join(process.cwd(), this.config.inputDir)

        // Load strings from assets/strings/
        const stringsPath = path.join(resourcesPath, 'strings')
        if (fs.existsSync(stringsPath)) {
            await this.loadStringResources(stringsPath)
        }

        // Load colors from assets/values/colors.json
        const colorsPath = path.join(resourcesPath, 'values', 'colors.json')
        if (fs.existsSync(colorsPath)) {
            const colorsContent = fs.readFileSync(colorsPath, 'utf-8')
            try {
                const colorsData = JSON.parse(colorsContent)

                // Iterate each key: objects are theme groups, strings are standalone colors
                if (typeof colorsData === 'object' && colorsData !== null) {
                    let themeCount = 0
                    let standaloneCount = 0
                    for (const [key, value] of Object.entries(colorsData)) {
                        if (typeof value === 'object' && !Array.isArray(value)) {
                            // Theme-based color group (e.g. "light", "dark")
                            this.themeData.push({
                                theme: key,
                                colors: value as Record<string, string>
                            })
                            themeCount++
                        } else if (typeof value === 'string') {
                            // Standalone color not tied to any theme
                            this.standaloneColors[key] = value
                            standaloneCount++
                        }
                    }
                    if (themeCount > 0 || standaloneCount > 0) {
                        this.manifest.colors = colorsData
                        console.log(`[ResourcePlugin] Colors: ${themeCount} theme(s), ${standaloneCount} standalone`)
                    }
                }
            } catch (error) {
                console.warn(`[ResourcePlugin] Failed to parse colors.json: ${error}`)
            }
        }

        // Load bools from assets/values/bools.json
        const boolsPath = path.join(resourcesPath, 'values', 'bools.json')
        if (fs.existsSync(boolsPath)) {
            const boolsContent = fs.readFileSync(boolsPath, 'utf-8')
            try {
                this.manifest.bools = JSON.parse(boolsContent)
            } catch (error) {
                console.warn(`[ResourcePlugin] Failed to parse bools.json: ${error}`)
            }
        }

        // Load numbers from assets/values/numbers.json
        const numbersPath = path.join(resourcesPath, 'values', 'numbers.json')
        if (fs.existsSync(numbersPath)) {
            const numbersContent = fs.readFileSync(numbersPath, 'utf-8')
            try {
                this.manifest.numbers = JSON.parse(numbersContent)
            } catch (error) {
                console.warn(`[ResourcePlugin] Failed to parse numbers.json: ${error}`)
            }
        }

        // Scan raw resources from assets/raw/ directory
        const rawDir = path.join(resourcesPath, 'raw')
        if (fs.existsSync(rawDir)) {
            await this.scanRawResources(rawDir)
            await this.generateRawJson(rawDir, resourcesPath)
        }

        // Scan drawable resources from assets/drawables/ directory
        const drawablesDir = path.join(resourcesPath, 'drawables')
        if (fs.existsSync(drawablesDir)) {
            this.manifest.drawables = this.scanDirectoryTree(drawablesDir)
        }

        // Scan font resources from assets/fonts/ directory
        const fontsDir = path.join(resourcesPath, 'fonts')
        if (fs.existsSync(fontsDir)) {
            this.manifest.fonts = this.scanDirectoryTree(fontsDir)
        }
    }

    /**
     * Load string resources for all locales
     */
    private async loadStringResources(stringsPath: string): Promise<void> {
        // Auto-detect available locales by scanning the strings directory
        const availableLocales: string[] = []

        if (fs.existsSync(stringsPath)) {
            const files = fs.readdirSync(stringsPath)
            for (const file of files) {
                if (file.endsWith('.json')) {
                    const locale = file.substring(0, file.length - 5)
                    availableLocales.push(locale)
                }
            }
        }

        console.log(`[ResourcePlugin] Detected locales: ${availableLocales.join(', ')}`)

        // Load all detected locales
        for (const locale of availableLocales) {
            const localePath = path.join(stringsPath, `${locale}.json`)
            if (fs.existsSync(localePath)) {
                try {
                    const content = fs.readFileSync(localePath, 'utf-8')
                    const strings = JSON.parse(content)

                    // Store in manifest for fallback compatibility
                    this.manifest.strings[locale] = strings

                    // Store in localeData for generation
                    this.localeData.push({
                        locale: locale,
                        strings: this.flattenObject(strings)
                    })
                } catch (error) {
                    console.warn(`[ResourcePlugin] Failed to load locale ${locale}: ${error}`)
                }
            }
        }

        // Ensure we have at least some locale data
        if (this.localeData.length === 0) {
            console.warn(`[ResourcePlugin] No locale data found`)
        }
    }

    /**
     * Generate main ArkTS resource access file
     */
    private async generateArkTSResources(): Promise<void> {
        const outputPath = path.join(process.cwd(), this.config.outputDir, 'resources.ets')
        const content = this.generateResourcesContent()

        // Ensure output directory exists
        const outputDir = path.dirname(outputPath)
        if (!fs.existsSync(outputDir)) {
            fs.mkdirSync(outputDir, { recursive: true })
        }

        fs.writeFileSync(outputPath, content, 'utf-8')
        console.log(`[ResourcePlugin] Generated: ${outputPath}`)
    }

    /**
     * Generate the main resources.ets file content
     */
    private generateResourcesContent(): string {
        const { packageName, defaultLocale } = this.config

        return `/*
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

// Auto-generated by resource-plugin - DO NOT EDIT MANUALLY

${this.generateResourceIndex()}
import { Color } from 'arktsx.ui'
import { MutableState, findNamedState, getCurrentStateManager } from "arkui.incremental.runtime"

${this.generateStringResources()}

${this.generateColorResources()}

${this.generateBoolResources()}

${this.generateNumberResources()}

${this.generateRawResources()}

${this.generateDrawableResources()}

${this.generateFontResources()}

/**
 * Main resource box - holds all application resources
 */
export class ResBox {
${this.localeData.length > 0 ? '    readonly strings: SResources = new SResources()\n' : ''}${this.manifest.colors ? '    readonly colors: CResources = new CResources()\n' : ''}${this.manifest.bools ? '    readonly bools: BResources = new BResources()\n' : ''}${this.manifest.numbers ? '    readonly numbers: NResources = new NResources()\n' : ''}${this.manifest.raw ? '    readonly raw: RResources = new RResources()\n' : ''}${this.manifest.drawables ? '    readonly drawables: DResources = new DResources()\n' : ''}${this.manifest.fonts ? '    readonly fonts: FResources = new FResources()\n' : ''}
}

/**
 * Global resource accessor instance
 */
export const $r: ResBox = new ResBox()
`
    }

    /**
     * Generate a comment block listing every $r.* access path for discoverability.
     */
    private generateResourceIndex(): string {
        const lines: string[] = []

        // Strings
        if (this.localeData.length > 0) {
            const defaultLocale = this.localeData.find(l => l.locale === this.config.defaultLocale) || this.localeData[0]
            const keys = Object.keys(defaultLocale.strings).sort()
            for (const key of keys) {
                lines.push(`//   $r.strings.${this.toCamelCase(key)}`)
            }
        }

        // Colors: themed
        const themedKeys = new Set<string>()
        for (const theme of this.themeData) {
            Object.keys(theme.colors).forEach(k => themedKeys.add(k))
        }
        for (const key of Array.from(themedKeys).sort()) {
            lines.push(`//   $r.colors.${this.toCamelCase(key)}`)
        }
        // Colors: standalone
        for (const key of Object.keys(this.standaloneColors).sort()) {
            lines.push(`//   $r.colors.${this.toCamelCase(key)}`)
        }

        // Bools
        if (this.manifest.bools) {
            for (const key of Object.keys(this.manifest.bools).sort()) {
                lines.push(`//   $r.bools.${this.toCamelCase(key)}`)
            }
        }

        // Numbers
        if (this.manifest.numbers) {
            for (const key of Object.keys(this.manifest.numbers).sort()) {
                lines.push(`//   $r.numbers.${this.toCamelCase(key)}`)
            }
        }

        // Raw (recursive tree walk)
        if (this.manifest.raw) {
            const walk = (node: RawNode, prefix: string) => {
                const entries = Object.entries(node).sort(([a], [b]) => a.localeCompare(b))
                for (const [key, value] of entries) {
                    const camelKey = this.toCamelCase(key)
                    const path = `${prefix}.${camelKey}`
                    if (typeof value === 'string') {
                        lines.push(`//   ${path}`)
                    } else {
                        walk(value, path)
                    }
                }
            }
            walk(this.manifest.raw, '$r.raw')
        }

        // Drawables (recursive tree walk)
        if (this.manifest.drawables) {
            const walk = (node: RawNode, prefix: string) => {
                const entries = Object.entries(node).sort(([a], [b]) => a.localeCompare(b))
                for (const [key, value] of entries) {
                    const camelKey = this.toCamelCase(key)
                    const path = `${prefix}.${camelKey}`
                    if (typeof value === 'string') {
                        lines.push(`//   ${path}`)
                    } else {
                        walk(value, path)
                    }
                }
            }
            walk(this.manifest.drawables, '$r.drawables')
        }

        // Fonts (recursive tree walk)
        if (this.manifest.fonts) {
            const walk = (node: RawNode, prefix: string) => {
                const entries = Object.entries(node).sort(([a], [b]) => a.localeCompare(b))
                for (const [key, value] of entries) {
                    const camelKey = this.toCamelCase(key)
                    const path = `${prefix}.${camelKey}`
                    if (typeof value === 'string') {
                        lines.push(`//   ${path}`)
                    } else {
                        walk(value, path)
                    }
                }
            }
            walk(this.manifest.fonts, '$r.fonts')
        }

        if (lines.length === 0) return '// No resources defined\n'

        return `/**
 * Resource index — all available access paths:
 *
${lines.join('\n')}
 */
`
    }

    /**
     * Generate string resource class with locale support
     */
    private generateStringResources(): string {
        if (this.localeData.length === 0) return '// No string resources defined'

        // Find default locale data
        const defaultLocaleData = this.localeData.find(l => l.locale === this.config.defaultLocale) || this.localeData[0]
        const defaultStrings = defaultLocaleData.strings

        // Collect all unique keys across all locales
        const allKeys = new Set<string>()
        for (const locale of this.localeData) {
            Object.keys(locale.strings).forEach(key => allKeys.add(key))
        }

        // Generate locale data storage
        let localeDataStr = '    private localeData: Record<string, Record<string, string>> = {\n'
        for (const locale of this.localeData) {
            localeDataStr += `        "${locale.locale}": {\n`
            for (const [key, value] of Object.entries(locale.strings)) {
                localeDataStr += `            "${key}": "${value}",\n`
            }
            localeDataStr += '        },\n'
        }
        localeDataStr += '    }\n'

        // Generate getter methods with fallback
        let methods = ''
        for (const key of Array.from(allKeys).sort()) {
            const camelCaseKey = this.toCamelCase(key)
            const defaultValue = defaultStrings[key] || ''
            methods += `    /** Resource ID: ${key} */\n`
            methods += `    get ${camelCaseKey}(): string {\n`
            methods += `        const currentLocale = this.currentLocale.value\n`
            methods += `        const localeStrings = this.localeData[currentLocale]\n`
            methods += `        // @SuppressWarnings("implicit-truthiness")\n`
            methods += `        return (localeStrings && localeStrings["${key}"]) ? localeStrings["${key}"]! : "${defaultValue}"\n`
            methods += `    }\n\n`
        }

        // Get available locales
        const availableLocales = this.localeData.map(l => `"${l.locale}"`).join(', ')

        return `/**
 * String resource accessor with reactive locale support
 * Usage: $r.strings.appName
 * Use $r.strings.setLocale("ru_RU") to switch locale
 */
export class SResources {
    private _currentLocale: MutableState<string> | undefined
    private get currentLocale(): MutableState<string> {
        if (this._currentLocale == undefined) {
            getCurrentStateManager().namedState("SResources:Locale", () => "${this.config.defaultLocale}")
            this._currentLocale = findNamedState<string>("SResources:Locale")
        }
        return this._currentLocale!
    }

${localeDataStr}

    /**
     * Set current locale for string resources
     * Available locales: ${availableLocales}
     */
    setLocale(locale: string): void {
        const availableLocales = [${availableLocales}]
        if (availableLocales.includes(locale)) {
            this.currentLocale.value = locale
        } else {
            console.warn(\`[SResources] Locale "\${locale}" not available. Using "\${this.currentLocale.value}"\`)
        }
    }

    /**
     * Get current locale
     */
    getLocale(): string {
        return this.currentLocale.value
    }

    /**
     * Get available locales
     */
    getAvailableLocales(): string[] {
        return [${availableLocales}]
    }

${methods}}
`
    }

    /**
     * Generate color resource class with theme support
     */
    private generateColorResources(): string {
        if (this.themeData.length === 0 && Object.keys(this.standaloneColors).length === 0) {
            return '// No color resources defined'
        }

        // Collect all unique color keys across all themes
        const allThemedKeys = new Set<string>()
        for (const theme of this.themeData) {
            Object.keys(theme.colors).forEach(key => allThemedKeys.add(key))
        }

        // Find default theme (prefer 'light' or 'default', otherwise first theme)
        const defaultTheme = this.themeData.find(t => t.theme === 'light') ||
                            this.themeData.find(t => t.theme === 'default') ||
                            this.themeData[0]
        const defaultColors = defaultTheme ? defaultTheme.colors : {}

        // --- Standalone color getters (no theme lookup) ---
        let standaloneMethods = ''
        for (const [key, value] of Object.entries(this.standaloneColors).sort(([a], [b]) => a.localeCompare(b))) {
            const camelCaseKey = this.toCamelCase(key)
            standaloneMethods += `    /** Resource ID: ${key} (standalone) */\n`
            standaloneMethods += `    get ${camelCaseKey}(): Color {\n`
            standaloneMethods += `        return Color.parse("${value}")\n`
            standaloneMethods += `    }\n\n`
        }

        // --- Theme data storage ---
        let themeDataStr = ''
        if (this.themeData.length > 0) {
            themeDataStr = '    private themeData: Record<string, Record<string, string>> = {\n'
            for (const theme of this.themeData) {
                themeDataStr += `        "${theme.theme}": {\n`
                for (const [key, value] of Object.entries(theme.colors)) {
                    themeDataStr += `            "${key}": "${value}",\n`
                }
                themeDataStr += '        },\n'
            }
            themeDataStr += '    }\n'
        }

        // --- Themed color getters ---
        let themedMethods = ''
        for (const key of Array.from(allThemedKeys).sort()) {
            const camelCaseKey = this.toCamelCase(key)
            const defaultValue = defaultColors[key] || '#000000'
            themedMethods += `    /** Resource ID: ${key} (themed) */\n`
            themedMethods += `    get ${camelCaseKey}(): Color {\n`
            themedMethods += `        const currentTheme = this.currentTheme.value\n`
            themedMethods += `        const themeColors = this.themeData[currentTheme]\n`
            themedMethods += `        // @SuppressWarnings("implicit-truthiness")\n`
            themedMethods += `        const colorValue = (themeColors && themeColors["${key}"]) ? themeColors["${key}"]! : "${defaultValue}"\n`
            themedMethods += `        return Color.parse(colorValue)\n`
            themedMethods += `    }\n\n`
        }

        // --- Theme switching boilerplate (only if themes exist) ---
        let themeBoilerplate = ''
        let currentThemeField = ''
        if (this.themeData.length > 0) {
            const availableThemes = this.themeData.map(t => `"${t.theme}"`).join(', ')
            currentThemeField = `    private _currentTheme: MutableState<string> | undefined
    private get currentTheme(): MutableState<string> {
        if (this._currentTheme == undefined) {
            getCurrentStateManager().namedState("CResources:Theme", () => "${defaultTheme!.theme}")
            this._currentTheme = findNamedState<string>("CResources:Theme")
        }
        return this._currentTheme!
    }

`
            themeBoilerplate = `
    /**
     * Set current theme for color resources
     * Available themes: ${availableThemes}
     */
    setTheme(theme: string): void {
        const availableThemes = [${availableThemes}]
        if (availableThemes.includes(theme)) {
            this.currentTheme.value = theme
        } else {
            console.warn(\`[CResources] Theme "\${theme}" not available. Using "\${this.currentTheme.value}"\`)
        }
    }

    /**
     * Get current theme
     */
    getTheme(): string {
        return this.currentTheme.value
    }

    /**
     * Get available themes
     */
    getAvailableThemes(): string[] {
        return [${availableThemes}]
    }
`
        }

        return `/**
 * Color resource accessor with reactive theme support
 * Usage: $r.colors.primary
 * Use $r.colors.setTheme("dark") to switch theme
 */
export class CResources {
${currentThemeField}
${themeDataStr}
${standaloneMethods}${themedMethods}${themeBoilerplate}}
`
    }

    /**
     * Generate bool resource class
     */
    private generateBoolResources(): string {
        if (!this.manifest.bools) return '// No bool resources defined'

        let methods = ''
        for (const [key, value] of Object.entries(this.manifest.bools)) {
            const camelCaseKey = this.toCamelCase(key)
            methods += `    /** Resource ID: ${key} */\n`
            methods += `    get ${camelCaseKey}(): boolean {\n`
            methods += `        return ${value}\n`
            methods += `    }\n\n`
        }

        return `/**
 * Boolean resource accessor
 * Usage: $r.bools.enabled
 */
export class BResources {
${methods}}
`
    }

    /**
     * Generate number resource class
     */
    private generateNumberResources(): string {
        if (!this.manifest.numbers) return '// No number resources defined'

        let methods = ''
        for (const [key, value] of Object.entries(this.manifest.numbers)) {
            const camelCaseKey = this.toCamelCase(key)
            methods += `    /** Resource ID: ${key} */\n`
            methods += `    get ${camelCaseKey}(): number {\n`
            methods += `        return ${value}\n`
            methods += `    }\n\n`
        }

        return `/**
 * Number resource accessor
 * Usage: $r.numbers.max_items
 */
export class NResources {
${methods}}
`
    }

    /**
     * Generate raw resource class (recursively builds nested directory classes)
     */
    private generateRawResources(): string {
        if (!this.manifest.raw) return '// No raw resources defined'

        const { subClasses, fields, methods } = this.buildNestedResourcesClass('R', 'RResources', this.manifest.raw, 'raw', 'Raw resources')

        // Emit nested sub-classes first, then the root class
        const allSubClasses = this.flattenSubClasses(subClasses)

        return allSubClasses + `/**
 * Raw resource accessor — preserves directory hierarchy
 * Usage: $r.raw.css.themeMockV1
 */
export class RResources {
${fields}${methods}}\n`
    }

    /**
     * Generate drawable resource class (recursively builds nested directory classes)
     */
    private generateDrawableResources(): string {
        if (!this.manifest.drawables) return '// No drawable resources defined'

        const { subClasses, fields, methods } = this.buildNestedResourcesClass('D', 'DResources', this.manifest.drawables, 'drawables', 'Drawable resources')

        // Emit nested sub-classes first, then the root class
        const allSubClasses = this.flattenSubClasses(subClasses)

        return allSubClasses + `/**
 * Drawable resource accessor — preserves directory hierarchy
 * Usage: $r.drawables.demo
 */
export class DResources {
${fields}${methods}}\n`
    }

    /**
     * Generate font resource class (recursively builds nested directory classes)
     */
    private generateFontResources(): string {
        if (!this.manifest.fonts) return '// No font resources defined'

        const { subClasses, fields, methods } = this.buildNestedResourcesClass('F', 'FResources', this.manifest.fonts, 'fonts', 'Font resources')

        // Emit nested sub-classes first, then the root class
        const allSubClasses = this.flattenSubClasses(subClasses)

        return allSubClasses + `/**
 * Font resource accessor — preserves directory hierarchy
 * Usage: $r.fonts.<fontName>
 */
export class FResources {
${fields}${methods}}\n`
    }

    /**
     * Recursively build a nested resource class from a RawNode tree.
     * Returns sub-class definitions, instance fields, and leaf getter methods.
     */
    private buildNestedResourcesClass(prefix: string, className: string, node: RawNode, basePath: string, label: string): {
        subClasses: Map<string, string>
        fields: string
        methods: string
    } {
        const subClasses = new Map<string, string>()
        let fields = ''
        let methods = ''

        const entries = Object.entries(node).sort(([a], [b]) => a.localeCompare(b))

        for (const [key, value] of entries) {
            const camelCaseKey = this.toCamelCase(key)

            if (typeof value === 'string') {
                // Leaf node: generate a getter
                const filePath = `${basePath}/${value}`
                methods += `    /** Resource ID: ${key} */\n`
                methods += `    get ${camelCaseKey}(): string {\n`
                methods += `        return "${filePath}"\n`
                methods += `    }\n\n`
            } else {
                // Branch node: generate a nested sub-class
                const subClassName = this.buildSubClassName(prefix, className, key)
                const child = this.buildNestedResourcesClass(prefix, subClassName, value, `${basePath}/${key}`, label)

                // Merge child's sub-classes
                for (const [name, def] of child.subClasses) {
                    subClasses.set(name, def)
                }

                const subClassBody = `/**
 * ${label} under "${key}/"
 */
export class ${subClassName} {
${child.fields}${child.methods}}\n`

                subClasses.set(subClassName, subClassBody)
                fields += `    readonly ${camelCaseKey}: ${subClassName} = new ${subClassName}()\n`
            }
        }

        return { subClasses, fields, methods }
    }

    /**
     * Build a PascalCase class name for a resource sub-directory.
     * "<prefix>" + parent stem + directory name + "Resources"
     */
    private buildSubClassName(prefix: string, parentName: string, dirName: string): string {
        const stem = parentName.slice(prefix.length).replace(/Resources$/, '')
        const dirPascal = this.toCamelCase(dirName).replace(/^./, c => c.toUpperCase())
        return `${prefix}${stem}${dirPascal}Resources`
    }

    /**
     * Flatten nested sub-class map into a single string of class definitions.
     */
    private flattenSubClasses(subClasses: Map<string, string>): string {
        let result = ''
        for (const body of subClasses.values()) {
            result += body
        }
        return result
    }

    /**
     * Scan raw resources directory and build a nested tree (RawNode).
     */
    private async scanRawResources(rawDir: string): Promise<void> {
        this.manifest.raw = this.scanDirectoryTree(rawDir, 'raw.json')
    }

    /**
     * Scan a directory and build a nested tree (RawNode).
     * Directories become branch nodes, files become leaf string values.
     * Leaf keys use the base filename (no extension) for clean getter names;
     * same-name collisions within a directory get an extension suffix.
     */
    private scanDirectoryTree(dir: string, skipFile?: string): RawNode {
        const root: RawNode = {}

        const scanDirectory = (currentDir: string, parent: RawNode): void => {
            const files = fs.readdirSync(currentDir)

            for (const file of files) {
                const filePath = path.join(currentDir, file)
                const stat = fs.statSync(filePath)

                if (stat.isDirectory()) {
                    const child: RawNode = {}
                    parent[file] = child
                    scanDirectory(filePath, child)
                } else if (stat.isFile() && file !== skipFile) {
                    const baseName = path.parse(file).name
                    const ext = path.parse(file).ext
                    // Avoid collisions within the same directory
                    const key = parent[baseName] !== undefined
                        ? `${baseName}_${ext.substring(1)}`
                        : baseName
                    parent[key] = file   // value = full filename with extension
                }
            }
        }

        scanDirectory(dir, root)
        return root
    }

    /**
     * Generate raw.json file with discovered resources (flat mapping for tooling)
     */
    private async generateRawJson(rawDir: string, resourcesBasePath: string): Promise<void> {
        const rawJsonPath = path.join(rawDir, 'raw.json')

        const flattenTree = (node: RawNode, prefix: string = ''): Record<string, string> => {
            const result: Record<string, string> = {}
            for (const [key, value] of Object.entries(node)) {
                const fullKey = prefix ? `${prefix}/${key}` : key
                if (typeof value === 'string') {
                    result[fullKey] = `raw/${fullKey}`
                } else {
                    Object.assign(result, flattenTree(value, fullKey))
                }
            }
            return result
        }

        const rawMappings = flattenTree(this.manifest.raw || {})
        const content = JSON.stringify(rawMappings, null, 2)
        fs.writeFileSync(rawJsonPath, content, 'utf-8')
        console.log(`[ResourcePlugin] Generated: ${rawJsonPath}`)
    }

    /**
     * Flatten nested object keys with dot notation
     */
    private flattenObject(obj: any, prefix: string = ''): Record<string, any> {
        const result: Record<string, any> = {}

        for (const [key, value] of Object.entries(obj)) {
            const newKey = prefix ? `${prefix}.${key}` : key

            if (typeof value === 'object' && value !== null && !Array.isArray(value)) {
                Object.assign(result, this.flattenObject(value, newKey))
            } else {
                result[newKey] = value
            }
        }

        return result
    }

    /**
     * Convert string to camelCase
     */
    private toCamelCase(str: string): string {
        return str
            .replace(/([a-z])([A-Z])/g, '$1_$2')
            .replace(/[^a-zA-Z0-9]/g, '_')
            .split('_')
            .map((word, index) => {
                if (index === 0) return word.toLowerCase()
                return word.charAt(0).toUpperCase() + word.slice(1).toLowerCase()
            })
            .join('')
    }
}