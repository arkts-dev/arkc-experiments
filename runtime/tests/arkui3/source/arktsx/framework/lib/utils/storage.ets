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
import { Platform, OS } from 'arktsx.graphics'
import { existsSync, Process } from 'arktsx.io'
import { DatabaseStorage, JsonFileStorage, JsonStorage, NamedStateMap } from 'arktsx.persist'

/*
    @ekorobeinikov. Oh. It’s impossible to convey the pain I went through debugging the `JSON.stringify` issue.
    There’s a similar problem with the `toString(radix)` method.
    I’ve temporarily switched to using SQLite.
*/
const DATABASE = Platform.os == OS.IOS // do not use db for awhile (ohos configuration)

function createDatabase(appName: string, storageName: string = 'storage.db'): DatabaseStorage {
    return new DatabaseStorage(getStorageDirectory(appName) + '/' + storageName)
}

function createJsonFile(appName: string, storageName: string = 'storage.json'): JsonFileStorage {
    return new JsonFileStorage(getStorageDirectory(appName) + '/' + storageName)
}

/**
 * A persistent key-value store that provides reactive mutable states
 * with automatic serialization to persistent storage.
 * Each state obtained via {@link getState} is a {@link MutableState}
 * whose changes are automatically persisted during the event loop.
 */
export class PersistentStorage extends NamedStateMap {
    /**
     * Creates a new persistent storage instance.
     *
     * @param appName - application name used for the storage directory
     * @param storageName - optional storage filename (default: `'storage.db'`)
     */
    constructor(appName: string, storageName?: string) {
        super(PersistentStorage.createStorage(appName, storageName))
    }

    /**
     * Factory method that selects the appropriate storage backend.
     *
     * @param appName - application name used for the storage directory
     * @param storageName - optional storage filename
     * @returns a storage backend ready for use by {@link NamedStateMap}
     */
    static createStorage(appName: string, storageName?: string): JsonStorage {
        return DATABASE ? createDatabase(appName, storageName) : createJsonFile(appName, storageName)
    }
}

/**
 * Get platform-specific storage directory path.
 *
 * Resolves the appropriate data directory for the current platform
 * by checking well-known environment variables and standard paths.
 *
 * @param appName - application name (used as subdirectory name)
 * @returns platform-specific directory path for storing application data
 */
export function getStorageDirectory(appName: string): string {
    const ohosHome = "/data/storage/el2/base/files"

    if (Platform.os == OS.OpenHarmony && existsSync(ohosHome))
        return ohosHome

    // Try to get platform-specific environment variables
    const process = Process.current()
    let baseDir: string

    // Android-specific detection
    if (Platform.os == OS.Android) {
        // Try EXTERNAL_STORAGE first (usually /storage/emulated/0)
        const externalStorage = process.getEnv("EXTERNAL_STORAGE")
        if (externalStorage.length > 0) {
            // Use external storage app-specific directory
            baseDir = externalStorage + "/Android/data/" + appName + "/files"
            return baseDir
        }
        // Try ANDROID_DATA (usually /data)
        const androidData = process.getEnv("ANDROID_DATA")
        if (androidData.length > 0) {
            // Internal data directory (may require appropriate permissions)
            baseDir = androidData + "/data/" + appName + "/files"
            return baseDir
        }
        // If no env vars, fall through to generic detection
    }

    if (Platform.os == OS.IOS) {
        const documentsPath = process.getEnv("CFFIXED_USER_HOME") + "/Documents"
        if (existsSync(documentsPath)) {
            baseDir = documentsPath + "/" + appName
            return baseDir
        }

        const cachesPath = process.getEnv("CFFIXED_USER_HOME") + "/Library/Caches"
        if (existsSync(cachesPath)) {
            baseDir = cachesPath + "/" + appName
            return baseDir
        }

        const appSupportPath = process.getEnv("CFFIXED_USER_HOME") + "/Library/Application Support"
        if (existsSync(appSupportPath)) {
            baseDir = appSupportPath + "/" + appName
            return baseDir
        }

        const homePath = process.getEnv("CFFIXED_USER_HOME")
        if (homePath && homePath.length > 0) {
            baseDir = homePath + "/" + appName
            return baseDir
        }

        const altHome = process.getEnv("HOME")
        if (altHome && altHome.length > 0) {
            if (altHome.includes("/Containers/")) {
                baseDir = altHome + "/Documents/" + appName
                return baseDir
            }
        }
    }

    // Check for XDG_DATA_HOME (Linux)
    const xdgDataHome = process.getEnv("XDG_DATA_HOME")
    if (xdgDataHome.length > 0) {
        baseDir = xdgDataHome
    } else {
        // Check for OHOS-specific home directory
        const ohosHome = process.getEnv("OHOS_HOME")
        if (ohosHome.length > 0) {
            baseDir = ohosHome
        } else {
            // Check for HOME (Unix-like)
            const home = process.getEnv("HOME")
            if (home.length > 0) {
                baseDir = home + "/.local/share"
            } else {
                // Check for APPDATA (Windows)
                const appData = process.getEnv("APPDATA")
                if (appData.length > 0) {
                    baseDir = appData
                } else {
                    // Fallback to current directory
                    baseDir = "."
                }
            }
        }
    }

    // Create app-specific subdirectory
    const dir = baseDir + "/" + appName
    // Note: We don't create the directory here; file write will fail if parent doesn't exist.
    // In a real implementation, we should ensure directory exists.
    return dir
}
