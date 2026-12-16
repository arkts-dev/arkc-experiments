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

import { SqliteDatabase } from "./generated"
import { Statement } from "./statement"
import { SqliteError } from "./error"
import { DatabaseOptions, PragmaOptions, ResultRow } from "./types"
import { ensureDirSync } from 'arktsx.io'

const SQLITE_OPEN_READONLY: int = 0x00000001
const SQLITE_OPEN_READWRITE: int = 0x00000002
const SQLITE_OPEN_CREATE: int = 0x00000004

export class Database {
  peer: SqliteDatabase
  private open_: boolean = false
  private inTxn_: boolean = false
  private opts_: DatabaseOptions = { memory: false, readOnly: false, fileMustExist: false, timeout: 5000 }

  constructor(filename: String, options?: DatabaseOptions) {
    // @SuppressWarnings("implicit-truthiness")
    if (options) {
      this.opts_ = options
    }
    this.peer = SqliteDatabase.create()

    let flags: int = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
    if (this.opts_.readOnly) {
      flags = SQLITE_OPEN_READONLY
    }
    if (this.opts_.fileMustExist) {
      flags = SQLITE_OPEN_READWRITE
    }
    let dbPath: String = filename
    if (this.opts_.memory || filename === ":memory:") {
      dbPath = ":memory:"
    }

    // Ensure directory exists before opening database
    if (!this.opts_.memory && dbPath !== ':memory:') {
      const lastSlash = dbPath.lastIndexOf('/')
      if (lastSlash > 0) {
        const dirPath = dbPath.substring(0, lastSlash)
        if (dirPath.length > 0) {
          ensureDirSync(dirPath)
        }
      }
    }

    const rc = this.peer.open(dbPath, flags)
    if (rc !== 0) {
      throw new SqliteError(this.peer.errmsg(), rc)
    }
    this.open_ = true

    const timeout: int = this.opts_.timeout > 0 ? this.opts_.timeout : 5000
    this.peer.setBusyTimeout(timeout)

    if (!this.opts_.readOnly) {
      this.peer.exec("PRAGMA journal_mode=WAL")
    }
  }

  prepare(sql: String): Statement {
    this.checkOpen()
    return new Statement(this, sql)
  }

  exec(sql: String): void {
    this.checkOpen()
    const rc = this.peer.exec(sql)
    if (rc !== 0) {
      throw new SqliteError(this.peer.errmsg(), rc)
    }
  }

  pragma(sql: String, options?: PragmaOptions): ResultRow[] | String | int {
    this.checkOpen()

    const lower: String = sql.toLowerCase().trim()
    if (lower.indexOf("pragma ") === 0 && sql.indexOf("=") > 0) {
      this.exec(sql)
      return 0
    }

    const stmt = this.prepare(sql)
    const results: ResultRow[] = stmt.all()

    // @SuppressWarnings("implicit-truthiness")
    if (options && options.simple) {
      if (results.length === 0) return ""
      const names: String[] = results[0].names()
      return names.length > 0 ? results[0].get(names[0]) : ""
    }
    return results
  }

  close(): void {
    if (!this.open_) return
    this.open_ = false
    this.inTxn_ = false
    this.peer.close()
  }

  transaction(fn: () => void): () => void {
    const wrapper = () => {
      if (this.inTxn_) {
        fn()
        return
      }
      this.exec("BEGIN")
      this.inTxn_ = true
      try {
        fn()
        this.exec("COMMIT")
        this.inTxn_ = false
      } catch (e) {
        this.exec("ROLLBACK")
        this.inTxn_ = false
        throw e
      }
    }
    return wrapper
  }

  get open(): boolean { return this.open_ }
  get inTransaction(): boolean { return this.inTxn_ }
  get memory(): boolean { return this.opts_.memory }
  get readOnly(): boolean { return this.opts_.readOnly }
  get name(): String {
    this.checkOpen()
    const stmt = this.prepare("PRAGMA database_list")
    const rows: ResultRow[] = stmt.all()
    if (rows.length > 0) {
      return rows[0].get("file")
    }
    return ""
  }

  private checkOpen(): void {
    if (!this.open_) throw new SqliteError("Database is closed", 0)
  }
}
