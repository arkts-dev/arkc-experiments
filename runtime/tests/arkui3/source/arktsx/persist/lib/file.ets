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
import { readFileSync, writeFileSyncPrivate, ensureDirSync } from 'arktsx.io'
import { JsonStorage } from './storage'

/**
 * JSON-file-backed implementation of {@link JsonStorage}.
 *
 * Provides direct key-value string access to an in-memory map.
 * Best suited for **small maps that change infrequently**,
 * such as application configuration or user preferences.
 *
 * On every {@link batch} call, the entire map is serialized
 * to a JSON string and written to disk.  This is an O(n) operation
 * proportional to the total number of entries, not just dirty ones.
 *
 * **Concurrency note:** Each instance maintains an independent in-memory map.
 * Two instances pointing to the same file path
 * will silently overwrite each other's changes — the last writer wins.
 * There is no file locking, advisory locking, or automatic reload-on-write detection.
 * For multi-instance access, use {@link DatabaseStorage} instead,
 * which benefits from SQLite's WAL-based concurrency.
 *
 * Useful for low-level storage operations
 * where reactive subscriptions are not needed.
 */
export class JsonFileStorage extends JsonStorage {
    private readonly map = new Map<string, string>()
    private readonly path: string
    private directoryEnsured = false

    /**
     * Creates a new file-backed string storage.
     * Loads existing entries from the JSON file, or initializes an empty map
     * if the file does not exist or cannot be parsed.
     *
     * @param path - file system path to the JSON storage file
     */
    constructor(path: string) {
        this.path = path
        try {
            const content = readFileSync(path)
            const element = JSON.parseJsonElement(content)
            const array = element.tryAsArray()
            if (array) {
                for (const entry of array) {
                    this.map.set(entry.getString('key'), JSON.stringifyJsonElement(entry.getElement('value')))
                }
            } else {
                for (const entry of element) {
                    this.map.set(entry[0], JSON.stringifyJsonElement(entry[1]))
                }
            }
        } catch (error) {
            console.log(`[JsonFileStorage] Could not load ${path}: ${error}`)
        }
    }

    /**
     * Retrieves the stored string value for the given name from the map.
     *
     * @param name - unique identifier for the stored value
     * @returns the stored string, or `undefined` if no entry exists
     */
    findContent(name: string): string | undefined {
        return this.map.get(name)
    }

    /**
     * Stores or deletes a string value for the given name in the map.
     * If `value` is `undefined`, the entry is deleted.
     * Otherwise, the entry is inserted or replaced.
     *
     * @param name - unique identifier for the stored value
     * @param value - the string to store, or `undefined` to delete the entry
     */
    setContent(name: string, value?: string): void {
        value === undefined
            ? this.map.delete(name)
            : this.map.set(name, value)
    }

    /**
     * Executes the given function, then writes the entire map to the JSON file.
     *
     * @param serialize - the function to execute before writing to the file
     */
    batch(serialize: () => void): void {
        serialize()
        if (!this.directoryEnsured) {
            const slashIndex = this.path.lastIndexOf("/")
            if (slashIndex > 0) { ensureDirSync(this.path.substring(0, slashIndex)) }
            this.directoryEnsured = true
        }
        const builder = new StringBuilder()
        let separator = c'{'
        for (const entry of this.map) {
            builder.append(separator).append(JSON.stringify(entry[0]))
            builder.append(c':').append(entry[1])
            separator = c','
        }
        const content = builder.append(c'}').toString()
        // Owner-only (0600): the storage file can hold credentials (e.g. API keys).
        writeFileSyncPrivate(this.path, content)
    }

    /**
     * Clears the in-memory map, releasing all held entries.
     *
     * **Note:** This method does **not** write pending changes to disk.
     * Callers must invoke {@link batch} before {@link close} to persist modifications.
     */
    close(): void {
        this.map.clear()
    }
}
