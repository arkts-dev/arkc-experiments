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

/**
 * Minimal SQLite test using raw SQL (avoiding bind)
 */
import { SqliteDatabase, SqliteStatement } from "arktsx.sqlite/generated"

export function main(): void {
  console.log("=== Test Start ===")
  
  const db = SqliteDatabase.create()
  let rc = db.open(":memory:", 0x00000006)
  console.log("open:", rc)
  
  rc = db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT)")
  console.log("create:", rc)
  
  // Insert using inline values (no bind)
  rc = db.exec("INSERT INTO test (name) VALUES ('Alice')")
  console.log("insert1:", rc, "rowid:", db.lastInsertRowid(), "changes:", db.changes())
  
  rc = db.exec("INSERT INTO test (name) VALUES ('Bob')")
  console.log("insert2:", rc, "rowid:", db.lastInsertRowid())
  
  // Use prepare/step directly (without bind for now)
  const stmt = db.prepare("SELECT id, name FROM test ORDER BY id")
  if (stmt) {
    console.log("prepared OK")
    while (true) {
      const steprc = stmt.step()
      if (steprc === 101) break  // SQLITE_DONE
      if (steprc !== 100) {
        console.log("step error:", steprc)
        break
      }
      console.log(" row:", stmt.columnName(0), "=", stmt.columnText(0), 
                  stmt.columnName(1), "=", stmt.columnText(1))
    }
    stmt.reset()
    stmt.finalize()
  }
  
  // Now test prepared statement with manual binding
  const stmt2 = db.prepare("INSERT INTO test (name) VALUES (?)")
  if (stmt2) {
    console.log("prepared insert OK")
    stmt2.bindText(1, "Charlie")
    const steprc = stmt2.step()
    console.log("insert step:", steprc)
    console.log("last rowid:", db.lastInsertRowid())
    stmt2.reset()
    stmt2.finalize()
    console.log("bind+step worked!")
  }
  
  db.close()
  console.log("=== Test End ===")
}
