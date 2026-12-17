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

import { Data, Typeface } from "arktsx.graphics"
import { DataLoader, HttpBinaryFetcher } from "./loader"
import { FontLoader, FontFamily } from "../graphics/fonts"
import { loadPainter, ImagePainter, ImagePainterLoader } from "../graphics/imagePainter"
import { LruCache } from "./cache"
import { HttpClient, RequestOptions } from "arktsx.http-client"
import { DirectBuffer } from "arktsx.io"

/**
 * Cache statistics interface.
 */
export interface CacheStats {
    dataCacheSize: int
    fontCacheSize: int
    painterCacheSize: int
    httpCacheSize: int  // Reserved for future HTTP caching
}

/**
 * Resource cache configuration options.
 * Allows configuring cache sizes for different resource types.
 */
export interface ResourceCacheConfig {
    // @SuppressWarnings("optional-interface-property")
    dataCacheSize?: int
    // @SuppressWarnings("optional-interface-property")
    fontLoaderCacheSize?: int
    // @SuppressWarnings("optional-interface-property")
    fontRegisteredCacheSize?: int
    // @SuppressWarnings("optional-interface-property")
    painterCacheSize?: int
}

/**
 * Centralized resource manager for the application.
 * Provides access to cached resource loading for images, fonts, data, and HTTP resources.
 * Integrates with existing loader infrastructure (DataLoader, FontLoader, ImagePainterLoader).
 */
export class ResourceManager {
    // Resource registry mapping logical IDs to URLs
    private resourceMap: Map<string, string> = new Map<string, string>()
    // Resource variants mapping logical IDs to arrays of URLs
    private resourceVariantsMap: Map<string, string[]> = new Map<string, string[]>()

    /**
     * Determine resource type from URL file extension.
     * @param url Resource URL
     * @returns "data", "font", or "image"
     */
    private getResourceTypeFromUrl(url: string): string {
        const lowerUrl = url.toLowerCase()
        if (lowerUrl.endsWith(".ttf") || lowerUrl.endsWith(".otf") || lowerUrl.endsWith(".woff") || lowerUrl.endsWith(".woff2")) {
            return "font"
        }
        if (lowerUrl.endsWith(".png") || lowerUrl.endsWith(".jpg") || lowerUrl.endsWith(".jpeg") ||
            lowerUrl.endsWith(".gif") || lowerUrl.endsWith(".svg") || lowerUrl.endsWith(".webp")) {
            return "image"
        }
        return "data"
    }

    /**
     * Creates a new ResourceManager.
     * @param maxCacheSize Maximum cache size (reserved for future implementation)
     */
    constructor(maxCacheSize: int = 1000) {
        // Cache parameter is reserved for future implementation
    }

    /**
     * Helper to load a resource trying multiple variants.
     * @param id Logical resource identifier
     * @param loader Function that loads a resource from URL
     * @returns Promise with loaded resource
     * @throws Error if all variants fail
     */
    private async loadWithVariants<T>(id: string, loader: (url: string) => Promise<T>): Promise<Awaited<T>> {
        const variants = this.resourceVariantsMap.get(id)
        if (variants !== undefined && variants.length > 0) {
            // Try each variant in order
            let lastError: Throwable | undefined
            for (const url of variants) {
                try {
                    return await loader(url)
                } catch (error) {
                    lastError = error
                    // Continue to next variant
                }
            }
            // All variants failed
            throw lastError ?? new Error(`Failed to load resource: ${id}`)
        } else {
            // No variants, use single URL
            const url = this.getResourceUrl(id)
            return await loader(url)
        }
    }

    /**
     * Register a resource with a logical ID.
     * @param id Logical resource identifier (e.g., "app.images.logo")
     * @param url URL where the resource can be loaded (file://, http://, https://)
     */
    registerResource(id: string, url: string): void {
        this.resourceMap.set(id, url)
    }

    /**
     * Register multiple resources at once.
     * @param resources Map of resource IDs to URLs
     */
    registerResources(resources: Map<string, string>): void {
        for (const entry of resources.entries()) {
            this.resourceMap.set(entry[0], entry[1])
        }
    }

    /**
     * Register an Android asset resource.
     * @param id Logical resource identifier
     * @param assetPath Path relative to Android assets directory (e.g., "images/logo.png")
     */
    registerAsset(id: string, assetPath: string): void {
        this.resourceMap.set(id, `asset://${assetPath}`)
    }

    /**
     * Register an iOS bundle resource.
     * @param id Logical resource identifier
     * @param bundlePath Path relative to app bundle (e.g., "Logo.png")
     */
    registerBundleResource(id: string, bundlePath: string): void {
        this.resourceMap.set(id, `bundle://${bundlePath}`)
    }

    /**
     * Register a HarmonyOS resource.
     * @param id Logical resource identifier
     * @param resourcePath Resource path (e.g., "graphic_logo")
     */
    registerHarmonyResource(id: string, resourcePath: string): void {
        this.resourceMap.set(id, `resource://${resourcePath}`)
    }

    /**
     * Register multiple variants for a resource.
     * Variants will be tried in order until one succeeds.
     * @param id Logical resource identifier
     * @param variants Array of URLs to try
     */
    registerResourceVariants(id: string, variants: string[]): void {
        this.resourceVariantsMap.set(id, variants)
        // Also set the first variant as the default for backward compatibility
        if (variants.length > 0) {
            this.resourceMap.set(id, variants[0])
        }
    }

    /**
     * Register a resource with density variants.
     * Automatically generates @2x, @3x, etc. variants based on the base URL.
     * @param id Logical resource identifier
     * @param baseUrl Base URL without density suffix (e.g., "images/logo.png")
     * @param densities Array of density factors to generate (e.g., [1, 2, 3])
     */
    registerResourceWithDensity(id: string, baseUrl: string, densities: int[] = [1, 2, 3]): void {
        const variants: string[] = []
        for (const density of densities) {
            if (density === 1) {
                variants.push(baseUrl)
            } else {
                // Insert @2x before file extension
                const lastDot = baseUrl.lastIndexOf('.')
                if (lastDot !== -1) {
                    const prefix = baseUrl.substring(0, lastDot)
                    const extension = baseUrl.substring(lastDot)
                    variants.push(`${prefix}@${density}x${extension}`)
                } else {
                    variants.push(`${baseUrl}@${density}x`)
                }
            }
        }
        this.registerResourceVariants(id, variants)
    }

    /**
     * Resolve a resource ID to its URL.
     * @param id Logical resource identifier
     * @returns URL for the resource
     * @throws Error if resource not registered
     */
    getResourceUrl(id: string): string {
        const url = this.resourceMap.get(id)
        if (url === undefined || url.length === 0) {
            throw new Error(`Resource not registered: ${id}`)
        }
        return url
    }

    /**
     * Get all variants for a resource ID.
     * @param id Logical resource identifier
     * @returns Array of URLs to try, or undefined if no variants registered
     */
    getResourceVariants(id: string): string[] | undefined {
        return this.resourceVariantsMap.get(id)
    }

    /**
     * Check if a resource ID is registered.
     * @param id Logical resource identifier
     * @returns true if resource is registered
     */
    hasResource(id: string): boolean {
        return this.resourceMap.has(id)
    }

    /**
     * Get all registered resource IDs.
     * @returns Array of registered resource IDs
     */
    getRegisteredResourceIds(): string[] {
        return Array.from(this.resourceMap.keys())
    }

    /**
     * Configure cache sizes for resource loaders.
     * @param config Configuration options for cache sizes
     */
    static configureCaches(config: ResourceCacheConfig): void {
        if (config.dataCacheSize !== undefined) {
            const size = config.dataCacheSize!
            DataLoader.configure(size)
        }
        if (config.fontLoaderCacheSize !== undefined || config.fontRegisteredCacheSize !== undefined) {
            const current = FontLoader.getCacheConfig()
            const loaderSize = config.fontLoaderCacheSize ?? current.loaderCacheSize
            const registeredSize = config.fontRegisteredCacheSize ?? current.registeredCacheSize
            FontLoader.configure(loaderSize, registeredSize)
        }
        if (config.painterCacheSize !== undefined) {
            const size = config.painterCacheSize!
            ImagePainterLoader.configure(size)
        }
    }

    /**
     * Load data from URL (file://, http://, https://).
     * Uses DataLoader internally with caching.
     * @param url URL to load
     * @returns Promise<Data>
     */
    async loadData(url: string): Promise<Data> {
        return DataLoader.load(url)
    }

    /**
     * Load font from URL.
     * Uses FontLoader internally with caching.
     * @param url URL to load
     * @returns Promise<Typeface | undefined>
     */
    async loadFont(url: string): Promise<Typeface | undefined> {
        const fontFamily = FontFamily.fromUrl(url)
        return FontLoader.load(fontFamily)
    }

    /**
     * Load image painter from URL.
     * Uses ImagePainterLoader internally with caching.
     *
     * The returned painter belongs to the cache, not to the caller: once another
     * holder in the framework leases the same url, eviction may close it. Paint it
     * and let it go — do not keep it past the frame. A component that needs to
     * hold an image across an update should read it through
     * `imagePainterState`, which leases it for the component's lifetime.
     * @param url URL to load
     * @returns Promise<ImagePainter>
     */
    async loadImage(url: string): Promise<ImagePainter> {
        return loadPainter(url)
    }

    /**
     * Load data using a registered resource ID.
     * Tries all registered variants if available.
     * @param id Logical resource identifier
     * @returns Promise<Data>
     */
    async loadResourceData(id: string): Promise<Data> {
        return this.loadWithVariants(id, (url: string) => this.loadData(url))
    }

    /**
     * Load font using a registered resource ID.
     * Tries all registered variants if available.
     * @param id Logical resource identifier
     * @returns Promise<Typeface | undefined>
     */
    async loadResourceFont(id: string): Promise<Typeface | undefined> {
        return this.loadWithVariants(id, (url: string) => this.loadFont(url))
    }

    /**
     * Load image using a registered resource ID.
     * Tries all registered variants if available.
     * @param id Logical resource identifier
     * @returns Promise<ImagePainter>
     */
    async loadResourceImage(id: string): Promise<ImagePainter> {
        return this.loadWithVariants(id, (url: string) => this.loadImage(url))
    }

    /**
     * Fetch binary data using a registered resource ID.
     * Tries all registered variants if available.
     * @param id Logical resource identifier
     * @param options HTTP request options
     * @returns Promise<DirectBuffer>
     */
    async fetchResourceBinary(id: string, options?: RequestOptions): Promise<DirectBuffer> {
        return this.loadWithVariants(id, (url: string) => this.fetchHttpBinary(url, options))
    }

    /**
     * Fetch binary data from HTTP/HTTPS URL with caching.
     * Uses HttpBinaryFetcher internally.
     * @param url HTTP/HTTPS URL
     * @param options HTTP request options
     * @returns Promise<DirectBuffer>
     */
    async fetchHttpBinary(url: string, options?: RequestOptions): Promise<DirectBuffer> {
        return HttpBinaryFetcher.fetchBinary(url, options)
    }

    /**
     * Prefetch resource by ID, automatically detecting type from URL extension.
     * Prefetches all registered variants if available.
     * Starts loading in background and caches result for future use.
     * Errors are logged but not thrown.
     * @param id Logical resource identifier
     */
    prefetchResource(id: string): void {
        try {
            const variants = this.resourceVariantsMap.get(id) ?? [this.getResourceUrl(id)]
            for (const url of variants) {
                const type = this.getResourceTypeFromUrl(url)
                switch (type) {
                    case "font":
                        const fontFamily = FontFamily.fromUrl(url)
                        FontLoader.load(fontFamily).catch((error) => {
                            console.log(`Prefetch failed for font resource ${id}: ${error.message}`)
                        })
                        break
                    case "image":
                        loadPainter(url).catch((error) => {
                            console.log(`Prefetch failed for image resource ${id}: ${error.message}`)
                        })
                        break
                    default: // data
                        DataLoader.load(url).catch((error) => {
                            console.log(`Prefetch failed for data resource ${id}: ${error.message}`)
                        })
                        break
                }
            }
        } catch (error) {
            console.log(`Prefetch failed for resource ${id}: ${error.message}`)
        }
    }

    /**
     * Prefetch data resource by ID.
     * Starts loading in background and caches result for future use.
     * Errors are logged but not thrown.
     * @param id Logical resource identifier
     */
    prefetchData(id: string): void {
        try {
            const url = this.getResourceUrl(id)
            DataLoader.load(url).catch((error) => {
                console.log(`Prefetch failed for data resource ${id}: ${error.message}`)
            })
        } catch (error) {
            console.log(`Prefetch failed for data resource ${id}: ${error.message}`)
        }
    }

    /**
     * Prefetch font resource by ID.
     * Starts loading in background and caches result for future use.
     * Errors are logged but not thrown.
     * @param id Logical resource identifier
     */
    prefetchFont(id: string): void {
        try {
            const url = this.getResourceUrl(id)
            const fontFamily = FontFamily.fromUrl(url)
            FontLoader.load(fontFamily).catch((error) => {
                console.log(`Prefetch failed for font resource ${id}: ${error.message}`)
            })
        } catch (error) {
            console.log(`Prefetch failed for font resource ${id}: ${error.message}`)
        }
    }

    /**
     * Prefetch image resource by ID.
     * Starts loading in background and caches result for future use.
     * Errors are logged but not thrown.
     * @param id Logical resource identifier
     */
    prefetchImage(id: string): void {
        try {
            const url = this.getResourceUrl(id)
            loadPainter(url).catch((error) => {
                console.log(`Prefetch failed for image resource ${id}: ${error.message}`)
            })
        } catch (error) {
            console.log(`Prefetch failed for image resource ${id}: ${error.message}`)
        }
    }

    /**
     * Prefetch multiple resources by ID.
     * Starts loading in background and caches results for future use.
     * Errors are logged but not thrown.
     * @param ids Array of logical resource identifiers
     */
    prefetchResources(ids: string[]): void {
        for (const id of ids) {
            this.prefetchResource(id)
        }
    }

    /**
     * Clear all caches.
     * Useful when memory is low or when switching contexts.
     */
    clearCaches(): void {
        DataLoader.clearCache()
        FontLoader.clearCache()
        ImagePainterLoader.clearCache()
    }

    /**
     * Get current cache statistics.
     * @returns Object with cache sizes
     */
    getCacheStats(): CacheStats {
        const fontSizes = FontLoader.getCacheSizes()
        return {
            dataCacheSize: DataLoader.getCacheSize(),
            fontCacheSize: fontSizes.loaderCacheSize + fontSizes.registeredCacheSize,
            painterCacheSize: ImagePainterLoader.getCacheSize(),
            httpCacheSize: 0  // HttpBinaryFetcher doesn't cache
        }
    }

    /**
     * Dispose of all resources.
     * Should be called when the ResourceManager is no longer needed.
     */
    dispose(): void {
        this.clearCaches()
    }
}

/**
 * Default ResourceManager instance for the application.
 * Should be obtained via ApplicationContext.getResourceManager().
 */
export let defaultResourceManager: ResourceManager | undefined = undefined

/**
 * Initialize the default ResourceManager instance.
 * @param maxCacheSize Maximum cache size
 */
export function initializeDefaultResourceManager(maxCacheSize: int = 1000): void {
    if (!defaultResourceManager) {
        defaultResourceManager = new ResourceManager(maxCacheSize)
    }
}

/**
 * Get the default ResourceManager instance.
 * @returns ResourceManager instance
 * @throws Error if not initialized
 */
export function getDefaultResourceManager(): ResourceManager {
    if (!defaultResourceManager) {
        throw new Error("Default ResourceManager not initialized. Call initializeDefaultResourceManager() first.")
    }
    return defaultResourceManager!
}