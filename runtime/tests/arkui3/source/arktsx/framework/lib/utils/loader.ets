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

import { LruCache } from "./cache"
import { Data, HostInterface } from "arktsx.graphics"
import { HttpClient, RequestOptions } from "arktsx.http-client"
import { DirectBuffer } from "arktsx.io"
import { AppImpl } from "../window/application"

/** Strips the query string so a signed access token never reaches a log line. */
function sanitizeUrl(url: string): string {
    const query = url.indexOf('?')
    return query >= 0 ? url.substring(0, query) : url
}

/**
 * Base class to create asynchronous cacheable loaders.
 *
 * Two budgets bound the cache: `maxCacheSize` entries and — for values whose
 * native footprint the caller can measure — `byteBudget` decoded bytes. The
 * budget matters more than the entry count for anything holding decoded pixels:
 * a thousand decoded photographs is tens of gigabytes, which on a client that
 * cycles through content is indistinguishable from a leak.
 *
 * Values can be *retained* by whoever is using them (`retain`/`release`). An
 * over-budget entry that is still retained is not dropped, and not closed until
 * its last user releases it; `closeValue` gives the eviction a deterministic
 * release instead of waiting for the next GC to finalize a wrapper.
 * @internal
 */
/**
 * How many closes pass between two history prunes. The prune walks two maps, so
 * it is amortized rather than run per close — and it has to run on the streaming
 * client at all, which never calls `clearCache`.
 */
const PRUNE_HISTORY_EVERY_CLOSES: int = 64

export class Loader<ValueType> {
    private readonly cache: LruCache<Promise<ValueType>>
    private readonly loader: (url: string) => Promise<ValueType>
    private readonly closeValue: ((value: ValueType) => void) | undefined
    private readonly sizeOf: ((value: ValueType) => int) | undefined
    private byteBudget: int
    private readonly sizes: Map<string, int> = new Map<string, int>()
    private readonly refs: Map<string, int> = new Map<string, int>()
    /** Over budget but still retained: would be dropped if its user let go. */
    private readonly pendingRelease: Set<string> = new Set<string>()
    /** Evicted from the LRU while retained: closed when its user lets go. */
    private readonly orphaned: Map<string, Promise<ValueType>> = new Map<string, Promise<ValueType>>()
    /**
     * Url → the promise whose value was already closed. The guard compares by
     * *promise identity*, not by the url's presence in this map: the same url can
     * be loaded again (a 404 that later serves 200), and a presence test would
     * then refuse to close the new value — leaving a live entry that no later
     * eviction could ever release.
     */
    private readonly closed: Map<string, Promise<ValueType>> = new Map<string, Promise<ValueType>>()
    /**
     * Urls a consumer has ever retained. Closing on eviction is only safe for
     * these: an entry nobody leased may be held by a caller that took the value
     * from `load()` and kept it (the loader cannot see that), so eviction drops
     * the cache's reference and lets the holder — or the GC — decide when it
     * dies. Leased entries are the framework's own image nodes, which release
     * explicitly.
     */
    private readonly everLeased: Set<string> = new Set<string>()
    private totalBytes: int = 0
    /** Closes since the last history prune (see `forgetDeadUrls`). */
    private closesSincePrune: int = 0

    constructor(
        loader: (url: string) => Promise<ValueType>,
        maxCacheSize: int = 1000,
        closeValue?: (value: ValueType) => void,
        sizeOf?: (value: ValueType) => int,
        byteBudget: int = 0,
    ) {
        this.loader = loader
        this.closeValue = closeValue
        this.sizeOf = sizeOf
        this.byteBudget = byteBudget
        this.cache = new LruCache<Promise<ValueType>>(maxCacheSize, (key: string, value: Promise<ValueType>) => {
            this.onCacheEvict(key, value)
        })
    }

    load(url: string): Promise<ValueType> {
        let promise = this.cache.get(url)
        if (!promise) {
            promise = this.loader(url)
            this.cache.set(url, promise)
            // A failed load must not stay cached: the URL may become readable
            // later — the artifact URLs the server hands out before their bytes
            // exist (see ImageUI in smarty) 404 first and serve 200 seconds
            // later — and while the rejected promise sits in the cache every
            // later load() replays that failure without touching the network, so
            // no retry can ever succeed. Concurrent callers share this one
            // attempt and still see the rejection; this handler only evicts.
            promise.catch((_error: Object): void => {
                if (this.cache.get(url) === promise) {
                    this.cache.delete(url)
                }
            })
            if (this.sizeOf !== undefined) {
                // Narrow once, while the guard is in scope: the check does not
                // survive into the callback.
                const sizeOf: (value: ValueType) => int = this.sizeOf!
                promise.then((value: ValueType) => {
                    // Only account for the value this promise produced: the url may
                    // have been evicted and re-loaded while it was in flight, and
                    // the replacement's size is its own promise's to record — the
                    // total would otherwise drift by the difference.
                    if (this.cache.get(url) !== promise) return
                    if (this.sizes.has(url)) return
                    const size = sizeOf(value)
                    this.sizes.set(url, size)
                    this.totalBytes += size
                    this.enforceBudget()
                }).catch((_error: Error) => {
                    // Nothing to account for: the failure handler above already
                    // evicted the rejected entry, and the caller sees the error.
                })
            }
        }
        return promise
    }

    /**
     * Mark the value as in use. A retained entry is never evicted out from under
     * its user: it is held (and its bytes still counted) until `release`.
     */
    retain(url: string): void {
        this.everLeased.add(url)
        this.refs.set(url, (this.refs.get(url) ?? 0) + 1)
    }

    /** Drop one retain; an over-budget entry closes when its last user lets go. */
    release(url: string): void {
        const remaining = (this.refs.get(url) ?? 0) - 1
        if (remaining > 0) {
            this.refs.set(url, remaining)
            return
        }
        this.refs.delete(url)
        if (this.pendingRelease.has(url)) {
            this.drop(url)
            return
        }
        const orphan = this.orphaned.get(url)
        if (orphan !== undefined) {
            this.orphaned.delete(url)
            this.close(orphan, url)
        }
    }

    /**
     * Drop every cached entry. Values still on screen at this moment are parked
     * as orphans and closed when their user releases them, so the bookkeeping the
     * eviction hook needs has to be cleared *before* the cache itself: clearing
     * afterwards would throw away exactly those orphans, and a released orphan
     * that can no longer be found is a decoded image left to the GC.
     */
    clearCache(): void {
        this.sizes.clear()
        this.pendingRelease.clear()
        this.totalBytes = 0
        this.cache.clear()
        this.forgetDeadUrls()
    }

    /**
     * Retune the budgets on the live instance.
     *
     * Deliberately not "throw the loader away and build another": a mounted
     * node's lease is owned by the node and holds only url strings, so it would
     * survive into an instance that knows nothing about it — the node's image
     * would be unprotected, and closing the old instance's entries would close
     * painters that are on screen at that moment.
     */
    reconfigure(maxEntries: int, byteBudget: int): void {
        this.byteBudget = byteBudget
        this.cache.setMaxEntries(maxEntries)
        this.enforceBudget()
    }

    /**
     * Drop urls that can no longer be closed — not cached, not leased, not
     * orphaned. Both sets are keyed by url and only mean anything while some
     * incarnation of that url is still alive; on a client that streams content for
     * days, keeping every url ever seen is retention for its own sake. Called
     * amortized on closes as well as on `clearCache`, because the long-running
     * client this bounds is exactly the one that never clears its cache.
     */
    private forgetDeadUrls(): void {
        const dead: string[] = []
        this.everLeased.forEach((url: string) => {
            if (this.isDead(url)) dead.push(url)
        })
        this.closed.forEach((_promise: Promise<ValueType>, url: string) => {
            if (!this.everLeased.has(url) && this.isDead(url)) dead.push(url)
        })
        for (let i = 0; i < dead.length; i++) {
            this.everLeased.delete(dead[i])
            this.closed.delete(dead[i])
        }
    }

    /** Not cached, not leased, not orphaned: nothing can reach this url again. */
    private isDead(url: string): boolean {
        return !this.cache.has(url) && !this.orphaned.has(url) && (this.refs.get(url) ?? 0) === 0
    }

    /**
     * Get the current cache size (number of entries).
     */
    getCacheSize(): int {
        return this.cache.size
    }

    /**
     * Shrink the cache in reaction to system memory pressure: `fraction` scales
     * the byte budget (0 drops everything not currently retained, 1 is a no-op).
     * Retained values are never dropped here — they are marked and released when
     * their last user lets go, so a trim cannot yank an image out of the frame
     * being painted.
     */
    trim(fraction: double): void {
        if (this.byteBudget <= 0) return
        const scaled = Math.max(0, Math.min(1, fraction))
        this.enforceBudget((this.byteBudget * scaled).toInt())
    }

    /** Evict least-recently-used entries until the byte budget holds again. */
    private enforceBudget(limit: int = this.byteBudget): void {
        if (limit <= 0 && this.byteBudget <= 0) return
        if (this.totalBytes <= limit) return
        // Walks the LRU in place rather than materializing its keys: this runs on
        // every load while the cache is over budget, and the cache holds up to
        // `maxCacheSize` keys. Deleting the entry being visited is well defined
        // for a Map iterator (only newly added keys could be visited twice).
        this.cache.forEachKeyUntil((key: string): boolean => {
            if (this.totalBytes <= limit) return false
            if ((this.refs.get(key) ?? 0) > 0) {
                // In use: hold the bytes, drop it as soon as the user releases.
                this.pendingRelease.add(key)
                return true
            }
            this.drop(key)
            return true
        })
    }

    private drop(url: string): void {
        this.pendingRelease.delete(url)
        // Deleting through the cache runs its eviction hook, which is the single
        // place that decides between closing and orphaning the value.
        this.cache.delete(url)
    }

    /** Bookkeeping for entries the LRU itself evicted (entry-count overflow). */
    private onCacheEvict(url: string, promise: Promise<ValueType>): void {
        const size = this.sizes.get(url)
        if (size !== undefined) {
            this.sizes.delete(url)
            this.totalBytes -= size
        }
        this.pendingRelease.delete(url)
        if ((this.refs.get(url) ?? 0) > 0) {
            // Still on screen: keep it alive (and out of the reach of a second
            // eviction) until its user releases, rather than closing it under
            // the renderer.
            this.orphaned.set(url, promise)
            return
        }
        this.refs.delete(url)
        this.close(promise, url)
    }

    private close(promise: Promise<ValueType>, url: string): void {
        const size = this.sizes.get(url)
        if (size !== undefined) {
            this.sizes.delete(url)
            this.totalBytes -= size
        }
        const closeValue = this.closeValue
        if (closeValue === undefined) return
        if (!this.everLeased.has(url)) return
        if (this.closed.get(url) === promise) return
        this.closed.set(url, promise)
        if (this.closesSincePrune + 1 >= PRUNE_HISTORY_EVERY_CLOSES) {
            this.closesSincePrune = 0
            this.forgetDeadUrls()
        } else {
            this.closesSincePrune++
        }
        promise.then((value: ValueType) => closeValue(value)).catch((_error: Error) => {
            // A rejected load carries no value to release; `load` already evicted
            // the entry and reported the failure to its caller.
        })
    }
}

/**
 * Generic HTTP binary fetcher - returns raw DirectBuffer.
 * Can be reused by any loader that needs binary data from HTTP.
 * Uses the Application's shared HttpClient singleton for all requests.
 * @internal
 */
export class HttpBinaryFetcher {
    /**
     * Optional callback invoked after each successful HTTP binary download.
     * Receives (url, totalBytes). Used for performance tracking.
     */
    static onBytesDownloaded: ((url: string, bytes: int) => void) | undefined = undefined

    /**
     * Size of each chunk when reading HTTP response from the stream.
     */
    private static readonly CHUNK_SIZE: int = 16384

    /**
     * Default HTTP redirect policy for loaders.
     */
    private static readonly DEFAULT_REQUEST_OPTIONS: RequestOptions = {
        followRedirects: true,
        maxRedirects: 10,
    }

    /**
     * Fetch binary data from HTTP/HTTPS URL.
     * Reads response in chunks, then concatenates into single buffer.
     * Caller is responsible for closing the returned buffer.
     * Uses the Application's shared HttpClient singleton.
     * @param url HTTP/HTTPS URL
     * @returns Promise with DirectBuffer containing the response data
     */
    static async fetchBinary(url: string, options?: RequestOptions): Promise<DirectBuffer> {
        // Use the Application's shared HttpClient singleton
        const client = AppImpl.getSharedHttpClient()
        if (!client) {
            throw new Error("[HttpBinaryFetcher] HttpClient not initialized — AppImpl.httpClient is undefined")
        }

        const chunks: DirectBuffer[] = []

        try {
            const requestOptions = options ?? HttpBinaryFetcher.DEFAULT_REQUEST_OPTIONS
            const response = await client.GetBinary(url, requestOptions)

            try {
                while (true) {
                    // Read into a 16KB chunk buffer
                    const chunkBuffer = new DirectBuffer(HttpBinaryFetcher.CHUNK_SIZE)

                    // Read directly into the chunk buffer from offset 0
                    const bytesRead: int = await response.reader.read(chunkBuffer, 0)
                    if (bytesRead <= 0) {
                        // EOF reached
                        chunkBuffer.close()
                        break
                    }

                    // Shrink chunk to actual bytes read and add to array
                    chunkBuffer.shrink(bytesRead)
                    chunks.push(chunkBuffer)
                }
            } finally {
                await response.reader.close()
            }

            // Check status code after reading: by then the transfer is complete
            // and the status code is guaranteed to be populated.
            const statusCode = await response.getStatusCode()
            if (statusCode < 200 || statusCode >= 300) {
                throw new Error(`HTTP error ${statusCode}`)
            }

            // Concatenate all chunks into single buffer
            const result = DirectBuffer.concat(chunks)
            const totalBytes = result.length()

            // Clean up chunk buffers
            for (const chunk of chunks) {
                chunk.close()
            }

            const onBytesDownloaded = HttpBinaryFetcher.onBytesDownloaded
            if (onBytesDownloaded) onBytesDownloaded(sanitizeUrl(url), totalBytes)

            return result

        } catch (error) {
            const msg = error.message
            console.error(`[HttpBinaryFetcher] fetch failed for ${sanitizeUrl(url)}: ${msg}`)
            if (error.stack) {
                console.error(`[HttpBinaryFetcher] stack: ${error.stack}`)
            }
            throw new Error(`HTTP fetch error: ${msg}`)
        }
    }
}

/**
 * Cacheable loader to get Data by URL.
 * Supports file://, http://, and https:// URLs.
 * @internal
 */
export class DataLoader {
    private static maxCacheSize: int = 1000
    /** Encoded-bytes budget for the load cache (see ImagePainterLoader for the same idea on decoded pixels). */
    private static byteBudget: int = 128 * 1024 * 1024

    /** Base URL for resolving relative HTTP paths (paths starting with "/"). Set at app init from connection config. */
    static baseUrl?: string

    /**
     * Root directory for resolving asset:// URLs.
     * Set at app init from ARKUI3_ASSETS_DIR env var, or defaults to "." (CWD).
     */
    static assetRoot?: string

    static configure(maxCacheSize: int, byteBudget: int = DataLoader.byteBudget): void {
        DataLoader.maxCacheSize = maxCacheSize
        DataLoader.byteBudget = byteBudget
        DataLoader.loader?.clearCache()
        DataLoader.loader = undefined
    }

    /**
     * Shrink the raw-bytes cache under system memory pressure: `fraction` of the
     * byte budget is kept (0 = drop everything not in use).
     */
    static onMemoryPressure(fraction: double): void {
        DataLoader.loader?.trim(fraction)
    }

    /** Set the base URL for resolving relative HTTP paths (e.g. "http://host:port"). */
    static setBaseUrl(url: string): void {
        let base = url
        if (base.endsWith("/")) {
            base = base.substring(0, base.length - 1)
        }
        DataLoader.baseUrl = base
        console.log(`[DataLoader] base URL set to: ${DataLoader.baseUrl}`)
    }

    /** Set the asset root directory for resolving asset:// URLs. */
    static setAssetRoot(root: string): void {
        let trimmed = root
        if (trimmed.endsWith("/")) {
            trimmed = trimmed.substring(0, trimmed.length - 1)
        }
        DataLoader.assetRoot = trimmed
        console.log(`[DataLoader] asset root set to: ${DataLoader.assetRoot}`)
    }

    private static loader?: Loader<Data>

    static async load(url: string): Promise<Data> {
        // Normalize: scheme-less relative paths → asset://
        if (!url.includes("://") && !url.startsWith("/")) {
            url = `asset://${url}`
        }
        let loader = DataLoader.loader
        if (!loader) {
            // Bounded by bytes as well as entries: these are encoded payloads
            // (images, fonts, page data) that can be megabytes each, so an
            // entry count alone lets the cache reach gigabytes. No close hook:
            // decoded values are handed to callers the loader cannot see, so
            // eviction drops the reference and frees at the holder's/GC's pace —
            // bounding the cache is the part that matters.
            DataLoader.loader = loader = new Loader<Data>(
                url => DataLoader.loadDataFromUrl(url),
                DataLoader.maxCacheSize,
                undefined,
                (value: Data) => value.size,
                DataLoader.byteBudget)
        }
        return loader!.load(url)
    }

    /**
     * Clear the DataLoader cache.
     */
    static clearCache(): void {
        DataLoader.loader?.clearCache()
    }

    /**
     * Get the DataLoader cache size.
     * @returns Number of cached entries, or 0 if loader not initialized
     */
    static getCacheSize(): int {
        return DataLoader.loader?.getCacheSize() ?? 0
    }

    /**
     * Reject asset paths that could escape the asset root: absolute paths and any
     * ".." segment. Server-provided asset URLs must not be able to read arbitrary
     * on-device files.
     */
    static isUnsafeAssetPath(path: string): boolean {
        if (path.startsWith("/")) return true
        for (const segment of path.split("/")) {
            if (segment === "..") return true
        }
        return false
    }

    /**
     * Load data from URL: file://, http://, https://, asset://, bundle://, resource://.
     * Binary-only: HTTP responses are stored in DirectBuffer and converted to Data.
     * Platform resources are handled via HostInterface.
     * @param url URL to load
     * @returns Promise<Data>
     */
    private static async loadDataFromUrl(url: string): Promise<Data> {
        // Handle asset:// URLs — resolve against configured asset root
        if (url.startsWith("asset://")) {
            const relativePath = url.substring("asset://".length)
            if (DataLoader.isUnsafeAssetPath(relativePath)) {
                throw new Error(`Unsafe asset path: ${relativePath}`)
            }
            const root = DataLoader.assetRoot ?? "."
            let filePath = `${root}/${relativePath}`
            let data = Data.makeFromFileName(filePath)
            if (data) {
                return data
            }
            // Fallback: try with "assets/" prefix (for local dev without runner)
            filePath = `${root}/assets/${relativePath}`
            data = Data.makeFromFileName(filePath)
            if (data) {
                return data
            }
            throw new Error(`Asset not found: ${relativePath}`)
        }

        // Handle platform-specific resource URLs (bundle://, resource://)
        if (url.startsWith("bundle://") || url.startsWith("resource://")) {
            return HostInterface.getDataFromUrl(url)
        }

        // Handle file:// URLs
        if (url.startsWith("file://")) {
            const path = url.substring(7)
            const data = Data.makeFromFileName(path)
            if (data) {
                return data
            } else {
                throw new Error(`Failed to load file: ${url}`)
            }
        }

        // Handle http:// and https:// URLs - use generic binary fetcher
        if (url.startsWith("http://") || url.startsWith("https://")) {
            return DataLoader.fetchDataFromHttp(url)
        }

        // Resolve relative HTTP paths (starting with "/") against server base URL
        // Used when server components send absolute-path URLs that need an origin
        // But first check if it's a local file path that exists on disk
        if (url.startsWith("/") && DataLoader.baseUrl) {
            // Try local file first — if it's a readable file path, load directly
            const data = Data.makeFromFileName(url)
            if (data) {
                return data
            }
            // Not a valid local file — resolve against server base URL
            const fullUrl = DataLoader.baseUrl + url
            console.log(`[DataLoader] resolved relative URL: ${url} → ${fullUrl}`)
            return DataLoader.fetchDataFromHttp(fullUrl)
        }

        // Try as relative file path
        const data = Data.makeFromFileName(url)
        if (data) {
            return data
        } else {
            throw new Error(`Failed to load data from URL: ${url}`)
        }
    }

    /**
     * Fetch HTTP/HTTPS URL and wrap binary data as Data.
     * Uses HttpBinaryFetcher for generic binary accumulation.
     * @param url HTTP/HTTPS URL
     * @returns Promise<Data>
     */
    private static async fetchDataFromHttp(url: string): Promise<Data> {
        const buffer = await HttpBinaryFetcher.fetchBinary(url)

        // Data now owns the native memory, so
        // DO NOT close DirectBuffer to avoid double-free!
        const data = Data.makeWithoutCopy(buffer.address(), buffer.length())

        if (!data) {
            throw new Error(`Failed to create Data from HTTP response`)
        }
        return data
    }
}
