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

import { common } from '@kit.AbilityKit'
import { fileIo as fs } from '@kit.CoreFileKit'
import zlib from '@ohos.zlib'
import { Log } from './Log'

/**
 * Extracts a named zip file from rawfile into the app sandbox (awaitable).
 * Throws if the file does not exist or decompression fails.
 */
export async function extractRawfileZip(
    context: common.UIAbilityContext,
    rawfileName: string,
    outDir?: string
): Promise<void> {
    const destDir = outDir ?? context.filesDir
    const data = context.resourceManager.getRawFileContentSync(rawfileName)
    Log.debug(`extracting ${rawfileName} (${data.byteLength} bytes) -> ${destDir}`)

    // zlib.decompressFile requires .zip extension on the input file
    const tmpZip = `${context.tempDir}/_tmp.zip`
    const tmpFile = fs.openSync(tmpZip, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC)
    fs.writeSync(tmpFile.fd, data.buffer)
    fs.closeSync(tmpFile)

    try {
        await zlib.decompressFile(tmpZip, destDir)
    } finally {
        try { fs.unlinkSync(tmpZip) } catch (_e) { /* best effort */ }
    }
}

const ASSETS_ZIP = "assets.zip"
const ASSETS_READY_STAMP = ".assets_ready"

function stampPath(context: common.UIAbilityContext): string {
    return `${context.filesDir}/${ASSETS_READY_STAMP}`
}

function assetsDir(context: common.UIAbilityContext): string {
    return `${context.filesDir}/assets`
}

function removeDir(dir: string): void {
    try {
        const entries = fs.listFileSync(dir)
        for (const name of entries) {
            const fullPath = `${dir}/${name}`
            try {
                const stat = fs.statSync(fullPath)
                if (stat.isDirectory()) {
                    removeDir(fullPath)
                } else {
                    fs.unlinkSync(fullPath)
                }
            } catch (_e) {
                // skip
            }
        }
        fs.rmdirSync(dir)
    } catch (_e) {
        // dir may not exist
    }
}

function hashUint8Array(data: Uint8Array): number {
    // djb2 hash — sufficient for detecting content changes (not cryptographic)
    let hash = 5381
    for (let i = 0; i < data.length; i++) {
        hash = ((hash << 5) + hash) + data[i]
        hash = hash & 0xFFFFFFFF // keep 32-bit unsigned
    }
    return hash
}

function readAssetsZipHash(context: common.UIAbilityContext): number {
    const data = context.resourceManager.getRawFileContentSync(ASSETS_ZIP)
    return hashUint8Array(data)
}

function debugListDir(dir: string, indent: string): void {
    try {
        const entries = fs.listFileSync(dir)
        for (const name of entries) {
            const fullPath = `${dir}/${name}`
            try {
                const stat = fs.statSync(fullPath)
                if (stat.isDirectory()) {
                    Log.info(`${indent}${name}/`)
                    debugListDir(fullPath, indent + "  ")
                } else {
                    Log.info(`${indent}${name}  (${stat.size} bytes)`)
                }
            } catch (_e) {
                Log.info(`${indent}${name}`)
            }
        }
    } catch (_e) {
        // dir listing failed
    }
}

/**
 * Checks whether the assets have been extracted and are up-to-date.
 * Reads the zip from rawfile and computes its hash — avoid calling if
 * you're about to call {@link extractRawfileAssets}.
 */
export function isRawfileAssetsReady(context: common.UIAbilityContext): boolean {
    try {
        const raw = fs.readTextSync(stampPath(context))
        const storedHash = parseInt(raw)
        if (Number.isInteger(storedHash) && storedHash === readAssetsZipHash(context)) {
            Log.debug(`up-to-date (stamp hash=${storedHash})`)
            return true
        }
        Log.debug(`stamp mismatch or invalid, needs extraction`)
        return false
    } catch (_e) {
        Log.debug(`no stamp found, needs extraction`)
        return false
    }
}

/**
 * Extracts ASSETS_ZIP from rawfile into filesDir/assets/.
 *
 * Logic:
 * 1. Reads the zip from rawfile, computes its djb2 hash.
 * 2. Checks .assets_ready stamp in filesDir — if hash matches, assets
 *    are up-to-date, returns immediately.
 * 3. Otherwise removes stale filesDir/assets/, recreates it, decompresses
 *    the zip into it, and writes the hash stamp on success.
 * 4. On failure logs the error (no stamp written, next launch retries).
 *
 * Returns a Promise that resolves when extraction completes (or
 * immediately if up-to-date or no assets.zip present).
 */
export function extractRawfileAssets(context: common.UIAbilityContext): Promise<void> {
    const outDir = assetsDir(context)
    try {
        const raws = context.resourceManager.getRawFileListSync('')
        if (raws.indexOf(ASSETS_ZIP) < 0) {
            Log.debug(`${ASSETS_ZIP} not found in rawfile`)
            return Promise.resolve()
        }
        // Read zip once, hash it, then decide
        const data = context.resourceManager.getRawFileContentSync(ASSETS_ZIP)
        const zipHash = hashUint8Array(data)
        try {
            const raw = fs.readTextSync(stampPath(context))
            const storedHash = parseInt(raw)
            if (Number.isInteger(storedHash) && storedHash === zipHash) {
                Log.info(`assets up-to-date at ${outDir} (hash=${zipHash})`)
                return Promise.resolve()
            }
            Log.debug(`hash changed (stored=${storedHash}, current=${zipHash}), re-extracting`)
        } catch (_e) {
            Log.debug(`no stamp, extracting (hash=${zipHash})`)
        }
        removeDir(outDir)
        fs.mkdirSync(outDir)
        return extractRawfileZip(context, ASSETS_ZIP, outDir).then(() => {
            const path = stampPath(context)
            const f = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC)
            fs.writeSync(f.fd, `${zipHash}`)
            fs.closeSync(f)
            Log.info(`assets extracted to ${outDir}`)
            if (Log.debugEnabled()) debugListDir(outDir, "")
        }).catch((err: Error) => {
            Log.info(`Failed to extract ${ASSETS_ZIP}: ${err.message}`)
        })
    } catch (_e) {
        return Promise.resolve()
    }
}

/**
 * Copies .abc files from rawfile to filesDir and returns a
 * two-element array consumed by the native module's start() call:
 *
 *   [0] — semicolon-separated paths to .abc files in filesDir
 *         (copied from rawfile)
 *   [1] — semicolon-separated paths to matching .an.so files under
 *         /data/storage/el1/bundle/libs/arm64 (installed by the package
 *         manager from libs/arm64-v8a/)
 *
 * Example return: ["etsstdlib.abc", "etsstdlib.an.so"]
 */
export function extractRawfileAbcLibs(context: common.UIAbilityContext): string[] {
    const abcDir = context.filesDir
    const anDir = "/data/storage/el1/bundle/libs/arm64"
    const abcList: string[] = []
    const anList: string[] = []

    try {
        const allFiles = context.resourceManager.getRawFileListSync('')
        Log.debug(`rawfile entries: [${allFiles.join(", ")}]`)
        for (const file of allFiles) {
            try {
                if (!file.endsWith(".abc")) {
                    Log.debug(`skip ${file} (not a lib)`)
                    continue
                }
                const uint8Array = context.resourceManager.getRawFileContentSync(file)
                const destPath = `${abcDir}/${file}`
                const destFile = fs.openSync(destPath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC)
                fs.writeSync(destFile.fd, uint8Array.buffer)
                fs.closeSync(destFile)
                Log.debug(`copy ${file} (${uint8Array.byteLength} bytes) -> ${destPath}`)

                abcList.push(destPath)
                const anName = file.substring(0, file.length - ".abc".length) + ".an.so"
                const anPath = `${anDir}/${anName}`
                if (fs.accessSync(anPath)) {
                    anList.push(anPath)
                    Log.debug(`found ${anName} at ${anPath}`)
                } else {
                    Log.debug(`${anName} not found at ${anPath}`)
                }
            } catch (_e) {
                // skip files that fail to read
            }
        }
    } catch (err) {
        Log.info(`Error: failed to list rawfile: ${err.message}`)
    }

    Log.debug(`abcList=${abcList.join(":")} anList=${anList.join(":")}`)
    return [abcList.join(':'), anList.join(':')]
}
