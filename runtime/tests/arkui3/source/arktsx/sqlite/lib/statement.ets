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

import { SqliteStatement } from "./generated"
import { Database } from "./database"
import { SqliteError } from "./error"
import { RowImpl } from "./row"
import { RunResult, ColumnInfo, ResultRow } from "./types"
import { DirectBuffer } from "arktsx.io"

const SQLITE_INTEGER: int = 1
const SQLITE_FLOAT: int = 2
const SQLITE_TEXT: int = 3
const SQLITE_BLOB: int = 4
const SQLITE_NULL: int = 5

const SQLITE_ROW: int = 100
const SQLITE_DONE: int = 101

export class Statement {
  private stmt_: SqliteStatement | null
  private db_: Database
  private sql_: String
  private raw_: boolean = false
  private pluck_: boolean = false
  private bound_: boolean = false

  constructor(db: Database, sql: String) {
    this.db_ = db
    this.sql_ = sql
    const stmt = db.peer.prepare(sql)
    if (stmt === undefined) {
      throw new SqliteError(db.peer.errmsg(), 1)
    }
    this.stmt_ = stmt
  }

  // #2 + #5: variadic args, zero-arg convenience
  run(...params: String[]): RunResult {
    this.ensureStmt()
    this.bindVariadic(params)
    const rc = this.stmt_!.step()
    if (rc !== SQLITE_ROW && rc !== SQLITE_DONE) {
      this.stmt_!.reset()
      throw new SqliteError(this.stmt_!.errmsg(), rc)
    }
    this.stmt_!.reset()
    this.bound_ = false
    return {
      changes: this.db_.peer.changes(),
      lastInsertRowid: this.db_.peer.lastInsertRowid(),
    }
  }

  // #2 + #5: variadic args, zero-arg convenience
  get(...params: String[]): ResultRow | undefined {
    this.ensureStmt()
    this.bindVariadic(params)
    const rc = this.stmt_!.step()
    if (rc === SQLITE_DONE) {
      this.stmt_!.reset()
      this.bound_ = false
      return undefined
    }
    if (rc !== SQLITE_ROW) {
      this.stmt_!.reset()
      throw new SqliteError(this.stmt_!.errmsg(), rc)
    }
    const row = this.extractRow()
    this.stmt_!.reset()
    this.bound_ = false
    return row
  }

  // #2 + #4 + #5: variadic args, zero-arg convenience + iteration
  all(...params: String[]): ResultRow[] {
    this.ensureStmt()
    this.bindVariadic(params)
    const rows: ResultRow[] = []
    while (true) {
      const rc = this.stmt_!.step()
      if (rc === SQLITE_DONE) break
      if (rc !== SQLITE_ROW) {
        this.stmt_!.reset()
        throw new SqliteError(this.stmt_!.errmsg(), rc)
      }
      rows.push(this.extractRow())
    }
    this.stmt_!.reset()
    this.bound_ = false
    return rows
  }

  // #4: row-by-row iteration via callback
  iterate(callback: (row: ResultRow) => void, ...params: String[]): void {
    this.ensureStmt()
    this.bindVariadic(params)
    while (true) {
      const rc = this.stmt_!.step()
      if (rc === SQLITE_DONE) break
      if (rc !== SQLITE_ROW) {
        this.stmt_!.reset()
        throw new SqliteError(this.stmt_!.errmsg(), rc)
      }
      callback(this.extractRow())
    }
    this.stmt_!.reset()
    this.bound_ = false
  }

  // Bind a blob parameter at the given 1-based index from a DirectBuffer.
  // After calling bindBlob for all blob params, call run() with the remaining
  // text params, or run() with no args if all params are bound.
  bindBlob(index: int, buf: DirectBuffer): Statement {
    this.ensureStmt()
    this.stmt_!.bindBlob(index, buf.address(), buf.length())
    this.bound_ = true
    return this
  }

  // #2: variadic args
  bind(...params: String[]): Statement {
    this.ensureStmt()
    this.bindVariadic(params)
    this.bound_ = true
    return this
  }

  raw(toggle?: boolean): Statement {
    this.raw_ = toggle !== undefined ? toggle : true
    if (this.raw_) this.pluck_ = false
    return this
  }

  pluck(toggle?: boolean): Statement {
    this.pluck_ = toggle !== undefined ? toggle : true
    if (this.pluck_) this.raw_ = false
    return this
  }

  columns(): ColumnInfo[] {
    this.ensureStmt()
    const count: int = this.stmt_!.columnCount()
    const cols: ColumnInfo[] = []
    for (let i = 0; i < count; i++) {
      cols.push({
        name: this.stmt_!.columnName(i),
        column: this.stmt_!.columnDeclaredType(i),
        table: this.stmt_!.columnTableName(i),
        database: this.stmt_!.columnDatabaseName(i),
        type: this.stmt_!.columnDeclaredType(i),
      })
    }
    return cols
  }

  get database(): Database { return this.db_ }
  get source(): String { return this.sql_ }
  get returnsData(): boolean {
    const s: String = this.sql_.toLowerCase().trim()
    return s.indexOf("select") === 0 || s.indexOf("pragma") === 0 || s.indexOf("explain") === 0
  }
  get reader(): boolean { return this.returnsData }

  private ensureStmt(): void {
    // @SuppressWarnings("implicit-truthiness")
    if (!this.stmt_) throw new SqliteError("Statement is finalized", 0)
  }

  // #2 + #3: variadic binding with proper type detection
  private bindVariadic(params: String[]): void {
    if (params.length === 0 && this.bound_) return
    if (params.length === 0) return

    const count: int = this.stmt_!.paramCount()
    if (count === 0) return

    // Validate param count — mismatch is almost certainly a bug
    if (params.length !== count) {
      throw new SqliteError(
        "Expected " + count + " parameters, got " + params.length,
        1  // SQLITE_ERROR
      )
    }

    for (let i = 0; i < count; i++) {
      this.bindValue(i + 1, params[i])
    }
  }

  // #3: bind as TEXT — SQLite handles type affinity on the SQL side
  private bindValue(index: int, value: String): void {
    // @SuppressWarnings("constant-condition")
    if (value === null || value === undefined) {
      this.stmt_!.bindNull(index)
      return
    }
    this.stmt_!.bindText(index, value)
  }

  private extractRow(): ResultRow {
    const count: int = this.stmt_!.columnCount()
    const names: String[] = []
    const values: String[] = []

    for (let i = 0; i < count; i++) {
      names.push(this.stmt_!.columnName(i))

      const t: int = this.stmt_!.columnType(i)
      switch (t) {
        case SQLITE_INTEGER:
          values.push(this.stmt_!.columnInt(i).toString())
          break
        case SQLITE_FLOAT:
          values.push(this.stmt_!.columnDouble(i).toString())
          break
        case SQLITE_TEXT:
          values.push(this.stmt_!.columnText(i))
          break
        case SQLITE_BLOB:
          values.push("[blob " + this.stmt_!.columnBytes(i).toString() + " bytes]")
          break
        case SQLITE_NULL:
        default:
          values.push("")
          break
      }
    }

    if (this.pluck_) {
      const pn: String[] = [names[0]]
      const pv: String[] = [values[0]]
      return new RowImpl(pn, pv)
    }

    if (this.raw_) {
      const rn: String[] = []
      const rv: String[] = []
      for (let i = 0; i < count; i++) {
        rn.push(i.toString())
        rv.push(values[i])
      }
      return new RowImpl(rn, rv)
    }

    return new RowImpl(names, values)
  }
}
