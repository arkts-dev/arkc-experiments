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

import {
    DirectBuffer,
    Dispatcher,
    ensureDirSync,
    existsSync,
    writeBufferToFile,
} from 'arktsx.io'
import { Dir, FileStat, Libc } from 'arktsx.libc'
import { Data } from 'arktsx.graphics'

/** Information about a tile stored in tileMap */
interface TileInfo {
    size: long
    timestamp: long
}

/**
 * Disk-based cache for map tiles with LRU eviction.
 * Stores raw tile binary data (PNG/JPEG bytes) for quick Image creation.
 */
export class TileDiskCache {
    private cacheDir: string
    private maxDiskSizeBytes: long
    private currentDiskSizeBytes: long = 0
    private fileCount: int = 0
    static readonly debug: boolean = false
    private cleanupTimerId: int | undefined = undefined
    private dispatcher: Dispatcher | undefined = undefined
    private maxConcurrentWrites: int = 10
    private pendingWrites: int = 0
    private maxWriteQueueSize: int = 50
    private writeQueue: Array<() => void> = []
    private tileMap: Map<string, TileInfo> = new Map<string, TileInfo>()

    /** Check if FileStat represents a directory using mode bits */
    private isDirectoryStat(stat: FileStat): boolean {
        // S_IFMT = 0o170000, S_IFDIR = 0o040000
        const S_IFMT = 0o170000
        const S_IFDIR = 0o040000
        return (stat.mode & S_IFMT) === S_IFDIR
    }

    /** Schedule cleanup on background thread to avoid blocking UI */
    private scheduleCleanup(): void {
        const dispatcher = this.dispatcher
        if (!dispatcher) {
            // Fallback to synchronous cleanup if no dispatcher provided
            this.cleanupIfNeeded()
            return
        }
        // Cancel previous cleanup timer if any
        if (this.cleanupTimerId !== undefined) {
            dispatcher.clearTimeout(this.cleanupTimerId as int)
            this.cleanupTimerId = undefined
        }
        // Schedule new cleanup with zero delay (next event loop)
        this.cleanupTimerId = dispatcher.setTimeout(() => {
            this.cleanupTimerId = undefined
            this.cleanupIfNeeded()
        }, 10)
    }

    /** Enqueue write operation with concurrency limiting */
    private enqueueWrite(task: () => void): void {
        const dispatcher = this.dispatcher
        if (!dispatcher) {
            // No dispatcher, execute synchronously
            task()
            return
        }
        if (this.pendingWrites < this.maxConcurrentWrites) {
            this.pendingWrites++
            dispatcher.setTimeout(() => {
                try {
                    task()
                } catch (e) {
                    console.warn(`[TileDiskCache] write task failed: ${e}`)
                } finally {
                    this.pendingWrites--
                    this.processWriteQueue()
                }
            }, 0)
        } else if (this.writeQueue.length < this.maxWriteQueueSize) {
            this.writeQueue.push(task)
        }
        // else: drop the write — queue is full, tile will be re-fetched if needed
    }

    /** Process next task from write queue if capacity available */
    private processWriteQueue(): void {
        const dispatcher = this.dispatcher
        if (!dispatcher) {
            return
        }
        if (this.pendingWrites >= this.maxConcurrentWrites) {
            return
        }
        if (this.writeQueue.length === 0) {
            return
        }
        const task = this.writeQueue.shift()!
        this.pendingWrites++
        dispatcher.setTimeout(() => {
            try {
                task()
            } catch (e) {
                console.warn(`[TileDiskCache] write task failed: ${e}`)
            } finally {
                this.pendingWrites--
                this.processWriteQueue()
            }
        }, 0)
    }

    /**
     * Create a new disk cache for tiles.
     * @param cacheDir Root directory for cache storage
     * @param maxDiskSizeMB Maximum cache size in megabytes (0 = disabled)
     * @param dispatcher Optional dispatcher for background operations
     */
    constructor(cacheDir: string, maxDiskSizeMB: number, dispatcher?: Dispatcher) {
        this.cacheDir = cacheDir
        this.maxDiskSizeBytes = Math.round(maxDiskSizeMB * 1024 * 1024).toInt()
        this.dispatcher = dispatcher
        this.ensureCacheDir()
        // Schedule initial cache scan on background thread to avoid blocking UI
        if (dispatcher) {
            dispatcher.setTimeout(() => {
                this.scanCacheDir()
            }, 5)
        } else {
            // Fallback to synchronous scan if no dispatcher provided
            this.scanCacheDir()
        }
    }

    /**
     * Ensure cache directory exists.
     */
    private ensureCacheDir(): void {
        try {
            ensureDirSync(this.cacheDir)
        } catch (e) {
            console.error(`[TileDiskCache] failed to create cache directory ${this.cacheDir}: ${e}`)
            throw e
        }
    }

    /**
     * Scan cache directory to calculate current size and file count.
     */
    private scanCacheDir(): void {
        this.currentDiskSizeBytes = 0
        this.fileCount = 0
        this.tileMap.clear()
        this.scanDirRecursive(this.cacheDir)
    }

    /**
     * Recursively scan directory and accumulate file sizes.
     */
    private scanDirRecursive(path: string): void {
        try {
            const dir = Dir.opendir(path)

            try {
                while (true) {
                    const entry = dir.readdir()
                    if (entry.length === 0) break

                    if (entry === '.' || entry === '..') continue

                    const entryPath = path + '/' + entry
                    const stat = Dir.stat(entryPath)
                    // @SuppressWarnings("implicit-truthiness")
                    if (!stat || stat.ino === 0) continue

                    if (this.isDirectoryStat(stat)) {
                        this.scanDirRecursive(entryPath)
                    } else {
                        this.currentDiskSizeBytes += stat.size
                        this.fileCount++
                        const tileId = this.pathToTileId(entryPath)
                        this.tileMap.set(tileId, {size: stat.size, timestamp: stat.mtime})
                    }
                }
            } finally {
                dir.closedir()
            }
        } catch (e) {
            // Ignore errors scanning cache directory
            console.warn(`[TileDiskCache] error scanning cache directory ${path}: ${e}`)
        }
    }

    /**
     * Get tile file path for given tile ID.
     * Tile ID format: "{z}/{x}/{y}"
     */
    private getTilePath(tileId: string): string {
        return this.cacheDir + '/' + tileId
    }

    /**
     * Ensure parent directories exist for tile path.
     */
    private ensureParentDirs(tilePath: string): void {
        const lastSlash = tilePath.lastIndexOf('/')
        if (lastSlash > 0) {
            const parentDir = tilePath.substring(0, lastSlash)
            if (parentDir.length > 0) {
                ensureDirSync(parentDir)
            }
        }
    }

    /**
     * Check if tile exists in disk cache.
     * @param tileId Tile ID in format "{z}/{x}/{y}"
     */
    hasTile(tileId: string): boolean {
        const tilePath = this.getTilePath(tileId)
        const exists = existsSync(tilePath)
        if (TileDiskCache.debug) console.log(`[TileDiskCache] hasTile ${tileId}, path=${tilePath}, exists=${exists}`)
        return exists
    }

    /**
     * Memory-map a cached tile's file as an Skia Data object.
     * The mapping is released (munmap) when Skia drops the last reference to the
     * Data, so it stays valid for the lifetime of any Image created from it — the
     * caller may close() the Data immediately after creating the Image.
     * @param tileId Tile ID in format "{z}/{x}/{y}"
     * @returns Data over the mapped file, or undefined if not found/unreadable
     */
    loadTileData(tileId: string): Data | undefined {
        const tilePath = this.getTilePath(tileId)
        if (TileDiskCache.debug) console.log(`[TileDiskCache] loadTileData ${tileId}, path=${tilePath}, exists=${existsSync(tilePath)}`)
        if (!existsSync(tilePath)) {
            if (TileDiskCache.debug) console.log(`[TileDiskCache] tile not found at ${tilePath}`)
            return undefined
        }
        const data = Data.makeFromMappedFile(tilePath)
        if (!data) {
            if (TileDiskCache.debug) console.log(`[TileDiskCache] makeFromMappedFile returned undefined for ${tilePath}`)
            return undefined
        }
        if (TileDiskCache.debug) console.log(`[TileDiskCache] mapped tile ${tileId}, size=${data.size} bytes`)
        // Update memory map with current timestamp for LRU tracking
        const now = Libc.gettimeofday_us() / 1000000 // seconds since epoch
        this.tileMap.set(tileId, {size: data.size.toLong(), timestamp: now})
        return data
    }

    /**
     * Save tile to disk cache.
     * @param tileId Tile ID in format "{z}/{x}/{y}.tile"
     * @param data DirectBuffer containing tile data
     * @note This method copies the buffer data (doesn't take ownership)
     */
    saveTile(tileId: string, data: DirectBuffer): void {
        if (this.maxDiskSizeBytes <= 0) {
            return // Disk cache disabled
        }

        const tilePath = this.getTilePath(tileId)
        const tempPath = tilePath + '.tmp'
        const oldStat = Dir.stat(tilePath)
        // @SuppressWarnings("implicit-truthiness")
        const oldSize: long = oldStat && oldStat.ino !== 0 ? oldStat.size : 0
        const dataLength = data.length()

        try {
            this.ensureParentDirs(tilePath)
            if (TileDiskCache.debug) console.log(`[TileDiskCache] saveTile ${tileId}, parent dirs ensured, tempPath=${tempPath}, finalPath=${tilePath}`)

            // Create a copy of the buffer data
            let copyBuffer: DirectBuffer | undefined = undefined
            copyBuffer = new DirectBuffer(dataLength)
            if (TileDiskCache.debug) console.log(`[TileDiskCache] created copy buffer size=${copyBuffer.length()}, source size=${dataLength}`)
            copyBuffer.copyFrom(data, 0, 0, dataLength)

            // Enqueue write operation
            this.enqueueWrite((): void => {
                try {
                    if (TileDiskCache.debug) console.log(`[TileDiskCache] writing to temp file ${tempPath}`)
                    writeBufferToFile(tempPath, copyBuffer)
                    if (TileDiskCache.debug) console.log(`[TileDiskCache] temp file written, checking exists: ${existsSync(tempPath)}`)

                    // Atomically rename temp file to final
                    Dir.rename(tempPath, tilePath)
                    if (TileDiskCache.debug) console.log(`[TileDiskCache] saved tile ${tileId} to ${tilePath}, size=${dataLength} bytes, final exists: ${existsSync(tilePath)}`)

                    // Update size tracking
                    const newSize = dataLength
                    const sizeDelta = newSize - oldSize
                    this.currentDiskSizeBytes += sizeDelta
                    if (oldSize === 0) {
                        this.fileCount++
                    }
                    if (TileDiskCache.debug) console.log(`[TileDiskCache] updated size tracking, currentDiskSizeBytes=${this.currentDiskSizeBytes}, fileCount=${this.fileCount}`)

                    // Update tile metadata map
                    const now = Libc.gettimeofday_us() / 1000000 // seconds since epoch
                    const timestamp = now
                    this.tileMap.set(tileId, {size: dataLength.toLong(), timestamp: timestamp})

                    // Clean up if we're over limit
                    this.scheduleCleanup()
                } catch (e) {
                    console.warn(`[TileDiskCache] failed to save tile to disk cache ${tilePath}: ${e}`)
                    // Clean up temp file on error
                    try {
                        if (existsSync(tempPath)) {
                            Dir.unlink(tempPath)
                        }
                    } catch (_) {}
                } finally {
                    copyBuffer.close()
                }
            })
        } catch (e) {
            console.warn(`[TileDiskCache] failed to prepare tile save for ${tilePath}: ${e}`)
            // Note: copyBuffer not created yet, nothing to clean up
        }
    }

    /**
     * Remove tile from disk cache.
     */
    private removeTile(tileId: string): boolean {
        const tilePath = this.getTilePath(tileId)
        try {
            const stat = Dir.stat(tilePath)
            // @SuppressWarnings("implicit-truthiness")
            if (!stat || stat.ino === 0) {
                // File doesn't exist, clean up stale map entry
                this.tileMap.delete(tileId)
                return false
            }
            Dir.unlink(tilePath)
            this.currentDiskSizeBytes -= stat.size
            this.fileCount--
            this.tileMap.delete(tileId)
            return true
        } catch (e) {
            console.warn(`[TileDiskCache] failed to remove tile ${tilePath}: ${e}`)
            return false
        }
    }

    /**
     * Extract tile ID from full file path.
     * Example: "/home/user/.local/share/arkui3map/tile-cache/12/3425/1670" -> "12/3425/1670"
     */
    private pathToTileId(fullPath: string): string {
        // Remove cacheDir prefix and any leading slash
        if (fullPath.startsWith(this.cacheDir)) {
            const tileId = fullPath.substring(this.cacheDir.length)
            // Remove leading slash if present
            if (tileId.startsWith('/')) {
                return tileId.substring(1)
            }
            return tileId
        }
        // If path doesn't start with cacheDir, return as-is (shouldn't happen)
        return fullPath
    }

    /**
     * Perform LRU eviction if disk usage exceeds maximum.
     * When cache is 100% full, evict files until cache is 80% full to avoid thrashing.
     */
    cleanupIfNeeded(): void {
        // Only trigger eviction when cache is at or over 100% full
        if (this.currentDiskSizeBytes < this.maxDiskSizeBytes) {
            return
        }

        if (TileDiskCache.debug) console.log(`[TileDiskCache] cleanup needed (${this.currentDiskSizeBytes} >= ${this.maxDiskSizeBytes}), evicting to 80%`)

        // Get all tiles sorted by timestamp (oldest first) from memory map
        const entries = Array.from(this.tileMap.entries())
        // Sort by timestamp ascending (oldest first)
        entries.sort((a, b) => (a[1].timestamp - b[1].timestamp).toInt())

        if (entries.length === 0) {
            if (TileDiskCache.debug) console.log(`[TileDiskCache] no tiles to evict`)
            return
        }

        if (TileDiskCache.debug) console.log(`[TileDiskCache] found ${entries.length} tiles in memory map, starting LRU eviction`)

        // Target size is 80% of maximum
        const targetSize = (this.maxDiskSizeBytes.toDouble() * 0.8).toInt()

        // Delete oldest tiles until we're at or under target size
        let deletedCount = 0
        let deletedSize: long = 0

        for (let i = 0; i < entries.length; i++) {
            if (this.currentDiskSizeBytes <= targetSize) {
                break // We've deleted enough
            }

            // Keep inferred tuple element types available to the pinned frontend.
            const tileId = entries[i][0]
            const info = entries[i][1]
            try {
                if (this.removeTile(tileId)) {
                    deletedCount++
                    deletedSize += info.size
                    if (TileDiskCache.debug) console.log(`[TileDiskCache] evicted ${tileId} (size=${info.size}, timestamp=${info.timestamp})`)
                }
            } catch (e) {
                console.warn(`[TileDiskCache] failed to evict ${tileId}: ${e}`)
            }
        }

        if (TileDiskCache.debug) console.log(`[TileDiskCache] eviction complete - removed ${deletedCount} tiles, freed ${deletedSize} bytes`)
        if (TileDiskCache.debug) console.log(`[TileDiskCache] new disk usage ${this.currentDiskSizeBytes} bytes, target ${targetSize} bytes, max ${this.maxDiskSizeBytes} bytes`)
    }

    /**
     * Clear all tiles from disk cache.
     */
    clear(): void {
        this.deleteDirContents(this.cacheDir)
        this.currentDiskSizeBytes = 0
        this.fileCount = 0
    }

    /**
     * Recursively delete directory contents without deleting the directory itself.
     */
    private deleteDirContents(path: string): void {
        try {
            const dir = Dir.opendir(path)

            try {
                while (true) {
                    const entry = dir.readdir()
                    if (entry.length === 0) break

                    if (entry === '.' || entry === '..') continue

                    const entryPath = path + '/' + entry
                    const stat = Dir.stat(entryPath)
                    // @SuppressWarnings("implicit-truthiness")
                    if (!stat || stat.ino === 0) continue

                    if (this.isDirectoryStat(stat)) {
                        this.deleteDirContents(entryPath)
                        Dir.rmdir(entryPath)
                    } else {
                        Dir.unlink(entryPath)
                    }
                }
            } finally {
                dir.closedir()
            }
        } catch (e) {
            console.warn(`[TileDiskCache] error deleting contents of ${path}: ${e}`)
        }
    }

    /**
     * Get current disk usage in bytes.
     */
    getDiskUsage(): long {
        return this.currentDiskSizeBytes
    }

    /**
     * Get number of cached tile files.
     */
    getFileCount(): int {
        return this.fileCount
    }

    /**
     * Get maximum disk cache size in bytes.
     */
    getMaxDiskSize(): long {
        return this.maxDiskSizeBytes
    }
}
