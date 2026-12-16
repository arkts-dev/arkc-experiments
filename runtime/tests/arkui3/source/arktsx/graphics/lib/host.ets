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

import { Data, Image, Typeface } from "./generated"

/**
 * Type for binary data storage.
 */
export type HostBinaryData = Uint8Array

/**
 * Host HTTP request.
 */
export class HostHttpRequest {
    public method?: string
    public url?: string
    /**
     * Creates a request with given HTTP method, i.e. GET/PUT
     *
     * @param method - HTTP method
     * @param url - address to connect
     */
    constructor(method?: string, url?: string) {
        this.method = method
        this.url = url
    }
}

/**
 * Host HTTP request headers.
 */
export class HostHttpHeaders {
    headers: [string, string][] = []
    add(key: string, value: string): HostHttpHeaders {
        this.headers.push([key, value])
        return this
    }
}

/**
 * Interface describing HTTP options.
 */
export class HostHttpOptions {
    headers?: HostHttpHeaders
    public dataType?: string

    /**
     * @param dataType - expected response data type ("text", "arraybuffer", "json")
     */
    constructor(dataType?: string) {
        this.dataType = dataType
    }

    addHeader(key: string, value: string): HostHttpOptions {
        if (!this.headers) this.headers = new HostHttpHeaders()
        this.headers!.add(key, value)
        return this
    }
}

/**
 * Interface describing HTTP response.
 */
export interface HostHttpResponse {
    text(): Promise<string>
    body(): Promise<HostBinaryData>
    arrayBuffer(): Promise<HostBinaryData>
    headers(): HostHttpHeaders
    url: string
    ok: boolean
    status: number
}

/**
 * PathInfo hold info about a file in a directory.
 * @param path - absolute or relative path
 * @param isDirectory - whether the path represents a directory.
 * @param isAbsolute - whether this path element represents absolute (true) or relative(false) path.
 * @param name - possible alias that'll be used for listing files. Defaults to path.
 */
export class PathInfo {
    public readonly path: string
    public readonly isDirectory: boolean
    public readonly isAbsolute: boolean
    public readonly name: string

    constructor(path: string,
        isDirectory: boolean,
        isAbsolute: boolean,
        name: string = path) {
        this.path = path
        this.isAbsolute = isAbsolute
        this.isDirectory = isDirectory
        this.name = name
    }

    equals(that: PathInfo): boolean {
        return this.path == that.path && this.isDirectory == that.isDirectory && this.isAbsolute == that.isAbsolute
    }

    toString(): string {
        return this.name != this.path ? this.name : this.path
    }
}

/**
 * Directory creation options.
 */
export interface MakeDirectoryOptions {
    /**
     * If directory creation to be recursive.
     */
    // @SuppressWarnings("optional-interface-property")
    recursive?: boolean
}

/**
 * Interface to platform functions for applications.
 */
export interface HostFunctions {
    /**
     * Perform HTTP/HTTPS request using host-specific HTTP mechanisms.
     *
     * @param url - URL for request
     * @param request - parameters for request, as request type (POST, GET)
     * @param options - request options, such as headers
     */
    fetchURL(url: string, request?: HostHttpRequest, options?: HostHttpOptions): Promise<HostHttpResponse>
    /**
     * Save binary data with given name, later could be retrieved with  `loadBlob`
     *
     * @param key - unique id of blob, if exists blob wil be rewritten
     * @param value - binary data for the blob
     */
    saveBlob(key: string, value: HostBinaryData): Promise<void>
    /**
     * Load binary data with given name, saved with `saveBlob`
     *
     * @param key - unique id of blob
     */
    loadBlob(key: string): Promise<HostBinaryData>
    /**
    * Remove binary data.
    *
    * @param key - unique id of blob
    */
    removeBlob(key: string): void
    /**
     * Parse JSON as a language-neutral object
     *
     * @param json - JSON string
     * @result - parsed object if input is valid
     */
    parseJSON(json: string): object | undefined
    /**
     * Decode string from UTF-8 binary data
     *
     * @param data - UTF-8 data to decode
     */
    decodeToString(data: HostBinaryData): string | undefined

    /**
     * Encode string to its UTF-8 representation.
     *
     * @param string - string to encode
     */
    encodeToData(string: string): HostBinaryData

    /**
     * Get current timestamp since some moment in the past in milliseconds.
     */
    timestamp(): number

    /**
     * Read file content, may throw an exception on platforms without file access.
     *
     * @param path path to file
     */
    readFile(path: string): Promise<Uint8Array>

    /**
     * Write file content, may throw an exception on platformHostFunctionsImpls without file access.
     * Will override existing file. Return true or false depending on if file operation successful.
     *
     * @param path path to file
     * @param data the content to write
     * @param flags optional host-specific flags
     */
    writeFile(path: string, data: Uint8Array): Promise<void>

    /**
     * Create a directory, potentially recursively.
     *
     * @param path to the directory
     * @param options controlling creation of directory
     */
    makeDirectory(path: string, options?: MakeDirectoryOptions): Promise<void>

    /**
    * Remove file.
    *
    * @param path path to file
    */
    removeFile(path: string): void
    /**
     * Enumerate files and directories in directory.
     *
     * @param path full path to the directory
     */
    enumerateFiles(path: string): Promise<Array<PathInfo>>
    /**
     * Checks if given path is a directory.
     *
     * @param path full path to the directory
     */
    isDirectory(path: string): boolean

    /**
     * Joins path parts in system dependent manner
     * @param from - full path to the source directory
     * @param to - file or directory additional part
     */
    joinPath(from: string, to: string): string

    /**
     * Get system dependent content root. This is ususally a link to "/" in Unix-like systems.
     * Returns a full path or a bogus string which defines content root for a specific system.
     */
    contentRoot(): string

    /**
     * Get home directory
     */
    homedir(): string
    /**
     * Load the data from resource.
     */
    loadResource(path: string): Promise<Data>
}


class HostFunctionsImpl implements HostFunctions {
    fetchURL(url: string, request?: HostHttpRequest, options?: HostHttpOptions): Promise<HostHttpResponse> {
        throw new Error("HostInterface is deprecated. Use framework DataLoader for URL fetching.")
    }

    saveBlob(key: string, value: HostBinaryData): Promise<void> {
        throw new Error("Method not implemented.")
    }

    loadBlob(key: string): Promise<HostBinaryData> {
        throw new Error("Method not implemented.")
    }

    removeBlob(key: string): void {
        throw new Error("Method not implemented.")
    }

    parseJSON(json: string): object | undefined {
        throw new Error("Method not implemented.")
    }

    decodeToString(data: HostBinaryData): string | undefined {
        throw new Error("Method not implemented.")
    }

    encodeToData(string: string): HostBinaryData {
        throw new Error("Method not implemented.")
    }

    timestamp(): number {
        throw new Error("Method not implemented.")
    }

    readFile(path: string): Promise<Uint8Array> {
        throw new Error("Method not implemented.")
    }

    writeFile(path: string, data: Uint8Array): Promise<void> {
        throw new Error("Method not implemented.")
    }

    makeDirectory(path: string, options?: MakeDirectoryOptions): Promise<void> {
        throw new Error("Method not implemented.")
    }

    removeFile(path: string): void {
        throw new Error("Method not implemented.")
    }

    enumerateFiles(path: string): Promise<Array<PathInfo>> {
        throw new Error("Method not implemented.")
    }

    isDirectory(path: string): boolean {
        throw new Error("Method not implemented.")
    }

    joinPath(from: string, to: string): string {
        throw new Error("Method not implemented.")
    }

    contentRoot(): string {
        throw new Error("Method not implemented.")
    }

    homedir(): string {
        throw new Error("Method not implemented.")
    }

    loadResource(path: string): Promise<Data> {
        // Default implementation: treat path as relative to current directory
        // Platform-specific implementations should override this
        const data = Data.makeFromFileName(path)
        if (data) {
            return Promise.resolve(data)
        } else {
            return Promise.reject(new Error(`Failed to load resource: ${path}`))
        }
    }
}

export class HostInterface {
    private static _functions: HostFunctions = new HostFunctionsImpl()

    static getResourceUrl(path: string): string {
        return path
    }

    static getResourcePath(path: string): string {
        return path
    }

    static async getDataFromUrl(urlString: string): Promise<Data> {
        // Handle file:// URLs
        if (urlString.startsWith("file://")) {
            let path = urlString.substring(7)
            let data = Data.makeFromFileName(path)
            if (data) {
                return data
            } else {
                throw new Error(`Failed to load data file: ${urlString}`)
            }
        }

        // HTTP/HTTPS URLs are no longer supported here
        if (urlString.startsWith("http://") || urlString.startsWith("https://")) {
            throw new Error(`HTTP fetching via HostInterface is deprecated. Use framework DataLoader instead for URL: ${urlString}`)
        }

        // Handle platform-specific resource URLs (bundle://, resource://).
        // Note: asset:// is now resolved by DataLoader in the framework package.
        if (urlString.startsWith("bundle://") || urlString.startsWith("resource://")) {
            // Strip scheme prefix and pass to platform loadResource
            const path = urlString.substring(urlString.indexOf("://") + 3)
            return HostInterface.getHostFunctions().loadResource(path)
        }

        // Fallback: try to load as local file
        let data = Data.makeFromFileName(urlString)
        if (data) {
            return data
        } else {
            throw new Error(`Failed to load data file: ${urlString}`)
        }
    }

    // User-visible host functions.
    static getHostFunctions(): HostFunctions {
        return HostInterface._functions
    }
}

export function getTypefaceFromUrl(url: string): Promise<Typeface> {
    return HostInterface.getDataFromUrl(url)
        .then(data => Typeface.makeFromData(data, 0))
}

export function getTypefaceFromResource(url: string): Promise<Typeface> {
    return getTypefaceFromUrl(HostInterface.getResourceUrl(url))
}

/**
 * @internal
 */
export function getImageFromUrl(url: string): Promise<Image> {
    return HostInterface.getDataFromUrl(url)
        .then(data => Image.makeFromEncodedData(data))
}

