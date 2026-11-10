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

import { HttpClient } from "arktsx.http-client"
import { Process, IOArrayBuffer } from "arktsx.io"
import { File, OpenFlags, FileMode } from "arktsx.libc"

/**
 * Format a simple progress bar string.
 */
function formatProgressBar(dltotal: number, dlnow: number): string {
    const width = 50
    if (dltotal > 0) {
        const percent = dlnow / dltotal
        const filled = Math.floor(percent * width)
        // Build bar using array for better performance
        const barChars = new Array<string>(width + 2, (_index: int): string => '') // '[' + width + ']'
        barChars[0] = '['
        for (let i = 0; i < width; i++) {
            if (i < filled) {
                barChars[i + 1] = '='
            } else if (i === filled) {
                barChars[i + 1] = '>'
            } else {
                barChars[i + 1] = ' '
            }
        }
        barChars[width + 1] = ']'
        const bar = barChars.join('')
        return `${bar} ${(percent * 100).toFixed(1)}% ${dlnow}/${dltotal} bytes`
    } else {
        // Unknown total - use cached '?' bar
        const bar = '[??????????????????????????????????????????]' // 50 '?'
        return `${bar} ${dlnow} bytes (total unknown)`
    }
}

// Interface for command-line arguments
interface FetchArgs {
    url: string
    output: string
}

/**
 * Simple fetch utility to download a file from URL and save to disk.
 * Shows download progress.
 *
 * Currently uses hardcoded URL for demonstration.
 * TODO: Add command-line argument parsing.
 */
async function fetchUrl(url: string, outputPath: string): Promise<boolean> {
    console.log(`Starting download: ${url}`)
    console.log(`Output file: ${outputPath}`)

    let file: File | undefined = undefined
    let client: HttpClient | undefined = undefined
    let totalBytes = 0
    let lastProgressUpdate = 0

    try {
        // Open file for writing (create, truncate)
        file = File.open(outputPath, OpenFlags.O_WRONLY | OpenFlags.O_CREAT | OpenFlags.O_TRUNC,
                        FileMode.S_IRUSR | FileMode.S_IWUSR | FileMode.S_IRGRP | FileMode.S_IROTH)

        // Create HTTP client
        client = new HttpClient()

        // Progress callback
        let lastPrinted: number = 0
        let lastTotal: number = 0
        const progressCallback = (dltotal: number, dlnow: number, ultotal: number, ulnow: number): int => {
            // Only print if dlnow increased by at least 32KB or total changed
            if (dlnow - lastPrinted >= 32768 || dltotal !== lastTotal) {
                console.log(formatProgressBar(dltotal, dlnow))
                lastPrinted = dlnow
                lastTotal = dltotal
            }
            return 0 // continue
        }

        // Start download
        console.log("Requesting URL...")
        const response = await client.GetBinary(url, { progressCallback })
        const reader = response.reader
        console.log("Got response, starting read...")
        // TODO: switch to DirectBuffer
        const chunk = new IOArrayBuffer(4096)

        while (true) {
            // Read chunk as Uint8Array
            const read = await reader.read(chunk, 0)
            if (read === 0) {
                console.log("EOF reached")
                break // EOF
            }
            // Write chunk to file directly from ArrayBuffer
            const bytesWritten = file.write(chunk.asArrayBuffer(), read)
            if (bytesWritten !== read) {
                console.error(`Failed to write all bytes: ${bytesWritten} != ${chunk.length}`)
                return false
            }

            totalBytes += read

        }
        chunk.close()

        // Get status code after reading complete
        const statusCode = await response.getStatusCode()
        console.log(`Download complete: ${totalBytes} bytes, HTTP status: ${statusCode}`)

        if (statusCode < 200 || statusCode >= 300) {
            console.error(`HTTP error: ${statusCode}`)
            return false
        }

        return true

    } catch (error) {
        console.error(`Download failed: ${error}`)
        console.error(error.stack)
        return false
    } finally {
        // Cleanup
        if (file) {
            file.close()
        }
        if (client) {
            client.shutdown()
        }
    }
}

/**
 * Extract filename from URL for default output name.
 */
function getFilenameFromUrl(url: string): string {
    // Simple extraction: take part after last slash
    const lastSlash = url.lastIndexOf('/')
    if (lastSlash >= 0 && lastSlash + 1 < url.length) {
        let filename = url.substring(lastSlash + 1)
        // Remove query parameters if any
        const queryIndex = filename.indexOf('?')
        if (queryIndex >= 0) {
            filename = filename.substring(0, queryIndex)
        }
        // Remove fragment if any
        const fragmentIndex = filename.indexOf('#')
        if (fragmentIndex >= 0) {
            filename = filename.substring(0, fragmentIndex)
        }
        // If filename is not empty and doesn't look like a directory
        if (filename.length > 0 && !filename.includes('/') && !filename.includes(':')) {
            return filename
        }
    }
    // Default fallback
    return "downloaded_file"
}

/**
 * Simple command-line argument parsing.
 * Supports: [URL] [output_filename]
 * If output_filename not provided, extracts from URL.
 */
function parseArgs(): FetchArgs {
    const argv = Process.current().getArgv()
    const url = argv.length > 0 ? argv[0] : "http://example.com"
    let output: string
    if (argv.length > 1) {
        output = argv[1]
    } else {
        output = getFilenameFromUrl(url)
    }

    console.log(`URL: ${url}`)
    console.log(`Output file: ${output}`)

    return { url, output }
}

export function main(): void {
    console.log("=== ArkTS Fetch Utility ===")
    console.log("Simple file downloader using HttpClient")
    console.log("")

    // Parse arguments (currently hardcoded)
    const args = parseArgs()

    // Already logged by parseArgs

    // Perform download
    fetchUrl(args.url, args.output).then(success => {
        if (success) {
            console.log("Fetch completed successfully")
        } else {
            console.error("Fetch failed")
            // Exit with error code (non-zero)
        }
    }).catch(error => {
        console.error(`Unexpected error: ${error.message}`)
    })
}
