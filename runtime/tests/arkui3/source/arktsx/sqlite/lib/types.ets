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

export interface ResultRow {
  get(name: String): String
  names(): String[]
}

export interface RunResult {
  changes: int
  lastInsertRowid: long
}

export interface DatabaseOptions {
  memory: boolean
  readOnly: boolean
  fileMustExist: boolean
  timeout: int
}

export interface ColumnInfo {
  name: String
  column: String
  table: String
  database: String
  type: String
}

export interface PragmaOptions {
  simple: boolean
}
