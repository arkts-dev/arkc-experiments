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

import { SqliteErrorCode } from "./generated"

/**
 * SQLite error with typed result code.
 *
 * Thrown by Database and Statement methods when the native call fails.
 * Use the `errorCode` property to compare against SqliteErrorCode enum values.
 *
 *   try { db.exec(sql) }
 *   catch (e) {
 *     if (e instanceof SqliteError && e.errorCode === SqliteErrorCode.SQLITE_CONSTRAINT_UNIQUE) { ... }
 *   }
 */
export class SqliteError extends Error {
  private code_: int

  constructor(message: String, rawCode_: int) {
    super(message)
    this.name = "SqliteError"
    this.code_ = rawCode_
  }

  /** The SqliteErrorCode enum value that maps to this error. */
  get errorCode(): SqliteErrorCode {
    return SqliteErrorCode.fromValue(this.code_)
  }
}
