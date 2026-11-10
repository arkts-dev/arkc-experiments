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
import { Database, Statement } from 'arktsx.sqlite'
import { JsonStorage } from './storage'

const CREATE_TABLE = `
CREATE TABLE IF NOT EXISTS arktsx_persist (name TEXT PRIMARY KEY, json TEXT NOT NULL)
`
const SELECT_ROW = `
SELECT json FROM arktsx_persist WHERE name = ?
`
const UPDATE_ROW = `
INSERT OR REPLACE INTO arktsx_persist (name, json) VALUES (?, ?)
`
const DELETE_ROW = `
DELETE FROM arktsx_persist WHERE name = ?
`

/**
 * SQLite-backed implementation of {@link JsonStorage}.
 *
 * Provides direct key-value string access to the SQLite database.
 * Best suited for **large datasets that may change frequently**,
 * as each {@link batch} call wraps individual INSERT/REPLACE/DELETE
 * operations in a single SQLite transaction — only dirty entries
 * produce writes, and the database file grows incrementally.
 *
 * Useful for low-level storage operations
 * where reactive subscriptions are not needed.
 */
export class DatabaseStorage extends JsonStorage {
    private readonly db: Database
    private readonly selectRow: Statement
    private readonly updateRow: Statement
    private readonly deleteRow: Statement

    /**
     * Creates a new database-backed string storage.
     * Initializes the SQLite database with optimal performance settings
     * and creates the persistent storage table if it doesn't exist.
     *
     * Database configuration:
     * - `journal_mode = WAL`: Write-Ahead Logging for better concurrent access
     * - `synchronous = NORMAL`: Balanced performance and data safety
     * - `busy_timeout = 5000`: Wait up to 5 seconds for database locks
     * - `journal_size_limit = 67108864`: Limit WAL file size to 64MB
     *
     * @param path - file system path to the SQLite database file
     */
    constructor(path: string) {
        this.db = new Database(path)
        this.db.exec('PRAGMA journal_mode = WAL')
        this.db.exec('PRAGMA synchronous = NORMAL')
        this.db.exec('PRAGMA busy_timeout = 5000')
        this.db.exec('PRAGMA journal_size_limit = 67108864')
        this.db.exec(CREATE_TABLE)
        this.selectRow = this.db.prepare(SELECT_ROW)
        this.updateRow = this.db.prepare(UPDATE_ROW)
        this.deleteRow = this.db.prepare(DELETE_ROW)
    }

    /**
     * Retrieves the stored string value for the given name from the database.
     *
     * @param name - unique identifier for the stored value
     * @returns the stored string, or `undefined` if no row exists
     */
    findContent(name: string): string | undefined {
        return this.selectRow.get(name)?.get('json')
    }

    /**
     * Stores or deletes a string value for the given name in the database.
     * If `value` is `undefined`, the row is deleted.
     * Otherwise, the row is inserted or replaced.
     *
     * @param name - unique identifier for the stored value
     * @param value - the string to store, or `undefined` to delete the row
     */
    setContent(name: string, value?: string): void {
        value === undefined
            ? this.deleteRow.run(name)
            : this.updateRow.run(name, value)
    }

    /**
     * Executes the given function within a database transaction.
     *
     * @param serialize - the function to execute within the transaction
     */
    batch(serialize: () => void): void {
        this.db.transaction(serialize)()
    }

    /**
     * Closes the database connection.
     */
    close(): void {
        this.db.close()
    }
}
