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

import { memo } from 'arkui.incremental.runtime.annotations'
import { MutableState, mutableState, remember } from 'arkui.incremental.runtime'
import { Data, Image, Platform, OS } from 'arktsx.graphics'
import { Dispatcher, existsSync } from 'arktsx.io'
import { LruCache } from '../utils/cache'
import { HttpBinaryFetcher } from '../utils/loader'
import { getStorageDirectory } from '../utils/storage'
import { TileDiskCache } from './tileDiskCache'

/** Default headers for OSM tile requests */
const OSM_TILE_HEADERS: string[] = [
    'Referer: https://github.com/openarkui3',
    'User-Agent: ArkUI3Map/1.0 (https://github.com/openarkui3)'
]

/**
 * Tile loader with LRU memory cache and optional disk cache.
 *
 * Priority is encoded by queue position: tiles returned by getVisibleTiles()
 * are iterated center-first and pushed to the back of a FIFO queue, so
 * center tiles are always dequeued first.
 *
 * Stale active requests (from a previous viewport/zoom) are retired when
 * new tiles arrive and all slots are busy. Retired HTTP requests continue
 * running in the background (their result goes to cache) but their slot
 * is immediately reused for the current viewport's tile.
 *
 * Internal state (guarded by mutex):
 *   cache         — LruCache<Image>   decoded tile images
 *   loading       — Set<string>        all in-flight keys (pending + active)
 *   activeKeys    — Set<string>        keys with an active HTTP fetch
 *   pendingQueue  — string[]           FIFO queue, center tiles at front
 */
export class TileLoader {
    private cache: LruCache<Image>
    private diskCache: TileDiskCache | undefined
    private tileServer: string
    private loading: Set<string>
    private activeKeys: Set<string>
    private activeOrder: Array<string>      // insertion-order for FIFO retirement
    private staleKeys: Set<string> = new Set<string>()  // active tiles from a previous viewport
    private lastChangeSignal: int = -1
    private maxConcurrent: int = 8
    private frameCount: int = 0
    private skipStartsUntil: int = 0       // debounce: skip fetch starts until this frame
    private pendingQueue: Array<string>
    private mutex: Mutex = new Mutex()
    private _dirtySignal: MutableState<int>
    private onTileError?: (z: number, x: number, y: number, error: string) => void
    static readonly debug: boolean = false

    constructor(tileServer: string, cacheSizeMB: number, onTileError?: (z: number, x: number, y: number, error: string) => void, diskCacheMB: number = 0, diskCacheDir?: string, dispatcher?: Dispatcher) {
        this.tileServer = tileServer
        const tileSizeBytes = 10 * 1024
        const cacheSizeTiles = Math.max(1, Math.floor(cacheSizeMB * 1024 * 1024 / tileSizeBytes))
        this.cache = new LruCache<Image>(cacheSizeTiles.toInt())
        this.loading = new Set<string>()
        this.activeKeys = new Set<string>()
        this.activeOrder = []
        this._dirtySignal = mutableState<int>(0)
        this.onTileError = onTileError
        this.pendingQueue = []

        if (diskCacheMB > 0) {
            try {
                let appName = 'arkui3map'
                if (Platform.os == OS.Android) {
                    appName = 'com.example.arkui_x_ndk'
                }
                const cacheDir = diskCacheDir ?? `${getStorageDirectory(appName)}/tile-cache`
                if (TileLoader.debug) console.log(`[TileLoader] initializing disk cache at ${cacheDir}, max ${diskCacheMB} MB`)
                this.diskCache = new TileDiskCache(cacheDir, diskCacheMB)
            } catch (e) {
                console.warn(`[TileLoader] failed to initialize disk cache: ${e}`)
                this.diskCache = undefined
            }
        } else {
            this.diskCache = undefined
        }
    }

    get dirtySignal(): MutableState<int> { return this._dirtySignal }

    get diskCacheEnabled(): boolean { return this.diskCache !== undefined }

    /**
     * Signal that the viewport may have changed (zoom, pan, rotation).
     * Only takes action if the changeSignal has actually changed since
     * the last call, so it is safe to call on every render frame.
     */
    viewportChanged(changeSignal: int): void {
        if (changeSignal === this.lastChangeSignal) return
        this.lastChangeSignal = changeSignal
        this.mutex.lock()
        try {
            for (let i = 0; i < this.pendingQueue.length; i++) {
                const key = this.pendingQueue[i]
                if (!this.activeKeys.has(key)) {
                    this.loading.delete(key)
                }
            }
            this.pendingQueue = []
            this.skipStartsUntil = this.frameCount + 3  // debounce 3 frames
            this.staleKeys.clear()
            for (let i = 0; i < this.activeOrder.length; i++) {
                this.staleKeys.add(this.activeOrder[i])
            }
        } finally {
            this.mutex.unlock()
        }
    }

    /**
     * Get tile image for given coordinates.
     * Returns cached image if available, otherwise starts async loading.
     *
     * @param z Zoom level
     * @param x Tile X coordinate
     * @param y Tile Y coordinate
     * @returns Image or undefined if not yet loaded
     */
    getTile(z: number, x: number, y: number): Image | undefined {
        if (!this.isValidTile(z, x, y)) {
            return undefined
        }

        const key = this.getTileKey(z, x, y)
        let keyToFetch: string | undefined = undefined

        this.mutex.lock()
        try {
            // 1. Check memory cache
            const cached = this.cache.get(key)
            if (cached) {
                return cached
            }

            // 2. Check if already loading (dedup for both pending and active)
            if (this.loading.has(key)) {
                return undefined
            }

            // 3. Check disk cache (if enabled)
            const diskCache = this.diskCache
            if (diskCache) {
                const data = diskCache.loadTileData(key)
                if (data) {
                    let image: Image | undefined = undefined
                    try {
                        image = Image.makeFromEncodedData(data)
                    } catch (e) {
                        // Decode failed — fall through to network fetch
                        image = undefined
                    } finally {
                        data.close()
                    }
                    if (image) {
                        this.cache.set(key, image)
                        return image
                    }
                }
            }

            // 4. Start fetch or queue
            this.loading.add(key)

            if (this.frameCount < this.skipStartsUntil) {
                // Debouncing — defer fetch starts to avoid thrashing during rapid zoom
                this.pendingQueue.push(key)
            } else if (this.activeKeys.size < this.maxConcurrent) {
                // Free slot — start immediately
                keyToFetch = key
                this.activeKeys.add(key)
                this.activeOrder.push(key)
            } else {
                // All slots busy — look for a stale tile to retire
                let retiredKey: string | undefined = undefined
                let retiredIdx: int = -1
                for (let i: int = 0; i < this.activeOrder.length; i++) {
                    const candidate = this.activeOrder[i]
                    if (this.staleKeys.has(candidate)) {
                        retiredKey = candidate
                        retiredIdx = i
                        break
                    }
                }
                if (retiredKey !== undefined) {
                    this.staleKeys.delete(retiredKey)
                    this.activeKeys.delete(retiredKey)
                    this.activeOrder.splice(retiredIdx, 1)
                    keyToFetch = key
                    this.activeKeys.add(key)
                    this.activeOrder.push(key)
                } else {
                    // All slots busy with current-frame tiles — queue
                    this.pendingQueue.push(key)
                }
            }
        } finally {
            this.mutex.unlock()
        }

        if (keyToFetch !== undefined && keyToFetch.length > 0) {
            this.fetchAndContinue(keyToFetch)
        }

        return undefined
    }

    /**
     * Prefetch tile (same as getTile).
     */
    prefetchTile(z: number, x: number, y: number): void {
        this.getTile(z, x, y)
    }

    /**
     * Called at the end of each draw frame. Increments the frame counter
     * and, if the debounce period has expired, flushes the pending queue
     * by retiring stale tiles and starting fetches for current tiles.
     */
    startPendingFetches(): void {
        let toFetch: Array<string> = []
        this.mutex.lock()
        try {
            this.frameCount++
            if (this.frameCount < this.skipStartsUntil) return
            // Debounce expired — flush pending queue
            while (this.pendingQueue.length > 0) {
                if (this.activeKeys.size < this.maxConcurrent) {
                    const key = this.pendingQueue.shift()!
                    this.activeKeys.add(key)
                    this.activeOrder.push(key)
                    toFetch.push(key)
                } else {
                    // Try to retire a stale tile to make room
                    let retired = false
                    for (let i: int = 0; i < this.activeOrder.length; i++) {
                        if (this.staleKeys.has(this.activeOrder[i])) {
                            const retiredKey = this.activeOrder[i]
                            this.staleKeys.delete(retiredKey)
                            this.activeKeys.delete(retiredKey)
                            this.activeOrder.splice(i, 1)
                            const key = this.pendingQueue.shift()!
                            this.activeKeys.add(key)
                            this.activeOrder.push(key)
                            toFetch.push(key)
                            retired = true
                            break
                        }
                    }
                    if (!retired) break
                }
            }
        } finally {
            this.mutex.unlock()
        }
        for (let i = 0; i < toFetch.length; i++) {
            this.fetchAndContinue(toFetch[i])
        }
    }

    /**
     * Dequeue and start the next pending request if a slot is available.
     */
    private tryStartNext(): void {
        let key: string | undefined = undefined
        this.mutex.lock()
        try {
            if (this.frameCount >= this.skipStartsUntil && this.activeKeys.size < this.maxConcurrent && this.pendingQueue.length > 0) {
                key = this.pendingQueue.shift()!
                this.activeKeys.add(key)
                this.activeOrder.push(key)
            }
        } finally {
            this.mutex.unlock()
        }
        if (key !== undefined && key.length > 0) {
            this.fetchAndContinue(key)
        }
    }

    /**
     * Fetch a single tile, update caches, then start the next pending request.
     */
    private async fetchAndContinue(key: string): Promise<void> {
        const [z, x, y] = this.parseTileKey(key)
        let image: Image | undefined = undefined
        try {
            image = await this.loadTileAsync(z, x, y)
        } catch (e) {
            console.error(`[TileLoader] unexpected error fetching ${key}: ${e}`)
        }

        // Update caches and release slot
        this.mutex.lock()
        try {
            this.loading.delete(key)
            // Only remove from active tracking if still there (might have been retired)
            if (this.activeKeys.has(key)) {
                this.activeKeys.delete(key)
                this.staleKeys.delete(key)
                // Remove from activeOrder
                const idx = this.activeOrder.indexOf(key)
                if (idx >= 0) {
                    this.activeOrder.splice(idx, 1)
                }
            }
            if (image) {
                this.cache.set(key, image)
            }
            this._dirtySignal.value++
        } finally {
            this.mutex.unlock()
        }

        this.tryStartNext()
    }

    private async loadTileAsync(z: number, x: number, y: number): Promise<Image | undefined> {
        if (!this.isValidTile(z, x, y)) {
            throw new Error(`Invalid tile coordinates: ${z}/${x}/${y}`)
        }
        const url = this.buildTileUrl(z, x, y)

        try {
            const buffer = await HttpBinaryFetcher.fetchBinary(url, {
                headers: OSM_TILE_HEADERS,
                followRedirects: true,
                maxRedirects: 10
            })

            const diskCache = this.diskCache
            if (diskCache) {
                diskCache.saveTile(this.getTileKey(z, x, y), buffer)
            }

            // Decode zero-copy: hand the buffer's malloc'd memory to Skia via
            // Data.makeFromMalloc, which takes ownership and frees it when the
            // image's deferred decode releases the SkData. No byte copy occurs.
            const data = Data.makeFromMalloc(buffer.address(), buffer.length())
            buffer.release()
            let image: Image | undefined = undefined
            try {
                image = Image.makeFromEncodedData(data)
            } finally {
                data.close()
            }

            return image
        } catch (error) {
            console.error(`[TileLoader] failed to load tile ${z}/${x}/${y}: ${error}`)
            this.onTileError?.(z, x, y, error.toString())
            return undefined
        }
    }

    private buildTileUrl(z: number, x: number, y: number): string {
        return this.tileServer
            .replace('{z}', z.toString())
            .replace('{x}', x.toString())
            .replace('{y}', y.toString())
    }

    private getTileKey(z: number, x: number, y: number): string {
        return `${z}/${x}/${y}`
    }

    private parseTileKey(key: string): [number, number, number] {
        const parts = key.split('/')
        return [parseInt(parts[0]), parseInt(parts[1]), parseInt(parts[2])]
    }

    private isValidTile(z: number, x: number, y: number): boolean {
        if (z < 0) return false
        const maxTile = Math.pow(2, z) - 1
        if (maxTile < 0) return false
        if (x < 0 || x > maxTile) return false
        if (y < 0 || y > maxTile) return false
        return true
    }

    clearCache(): void {
        this.mutex.lock()
        try {
            this.cache.clear()
            this.loading.clear()
            this.activeKeys.clear()
            this.activeOrder = []
            this.staleKeys.clear()
            this.lastChangeSignal = -1
            this.pendingQueue = []
            this.frameCount = 0
            this.skipStartsUntil = 0
        } finally {
            this.mutex.unlock()
        }
        const diskCache = this.diskCache
        if (diskCache) {
            diskCache.clear()
        }
    }

    get cacheSize(): number {
        return this.cache.size
    }
}

@memo
export function rememberTileLoader(
    tileServer: string = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    cacheSizeMB: number = 50,
    diskCacheMB: number = 200,
    diskCacheDir?: string,
    dispatcher?: Dispatcher
): TileLoader {
    return remember(() => new TileLoader(tileServer, cacheSizeMB, undefined, diskCacheMB, diskCacheDir, dispatcher))
}
