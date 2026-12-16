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

import { Database, SqliteError, ResultRow, SqliteErrorCode } from "arktsx.sqlite"

function main() {
  console.log("=== arktsx.sqlite Demo ===")

  // --- In-memory database ---
  console.log("\n1. Basic CRUD with in-memory DB")
  const db = new Database(":memory:")
  console.log("  Database open: " + db.open)

  db.exec("CREATE TABLE IF NOT EXISTS users (" +
    "id INTEGER PRIMARY KEY, " +
    "name TEXT NOT NULL, " +
    "email TEXT UNIQUE, " +
    "age INTEGER" +
  ")")
  console.log("  Table created")

  // --- Prepared statement with positional params (all strings) ---
  const insert = db.prepare("INSERT INTO users (name, email, age) VALUES (?, ?, ?)")
  const r1 = insert.run("Alice", "alice@example.com", "30")
  console.log("  Inserted Alice: changes=" + r1.changes + ", rowid=" + r1.lastInsertRowid)

  const r2 = insert.run("Bob", "bob@example.com", "25")
  console.log("  Inserted Bob: changes=" + r2.changes + ", rowid=" + r2.lastInsertRowid)

  // --- Query with get() ---
  const byEmail = db.prepare("SELECT id, name, email, age FROM users WHERE email = ?")
  const alice = byEmail.get("alice@example.com")
  // @SuppressWarnings("implicit-truthiness")
  if (alice) {
    console.log("  Found Alice: name=" + alice.get("name") + ", age=" + alice.get("age"))
  }

  // --- Query with all() ---
  const allStmt = db.prepare("SELECT id, name, age FROM users ORDER BY name")
  const rows = allStmt.all()
  console.log("  All users: " + rows.length)
  for (let i = 0; i < rows.length; i++) {
    const row = rows[i]
    console.log("    [" + row.get("id") + "] " + row.get("name") + " (" + row.get("age") + ")")
  }

  // --- Variadic insert ---
  db.prepare("INSERT INTO users (name, email, age) VALUES (?, ?, ?)").run("Charlie", "charlie@example.com", "35")
  console.log("  Inserted Charlie via variadic params")

  // --- Transactions ---
  console.log("\n2. Transactions")
  const bulkInsert = db.transaction(() => {
    for (let i = 1; i <= 5; i++) {
      db.prepare("INSERT INTO users (name, email, age) VALUES (?, ?, ?)")
        .run("User" + i, "user" + i + "@test.com", String(20 + i))
    }
  })
  bulkInsert()
  console.log("  Bulk inserted 5 users in transaction")

  const count = db.prepare("SELECT COUNT(*) as cnt FROM users").get()
  // @SuppressWarnings("implicit-truthiness")
  console.log("  Total users: " + (count ? count.get("cnt") : "?"))

  // --- Transaction rollback ---
  try {
    const badTxn = db.transaction(() => {
      db.prepare("INSERT INTO users (name, email, age) VALUES (?, ?, ?)").run("Dave", "dave@test.com", "40")
      throw new Error("simulated failure")
    })
    badTxn()
  } catch (_e) {
    console.log("  Transaction rolled back as expected")
  }
  const afterRollback = db.prepare("SELECT COUNT(*) as cnt FROM users").get()
  // @SuppressWarnings("implicit-truthiness")
  console.log("  Users after rollback: " + (afterRollback ? afterRollback.get("cnt") : "?"))

  // --- Raw mode ---
  console.log("\n3. Raw mode")
  const rawStmt = db.prepare("SELECT id, name, age FROM users WHERE age >= ?")
  rawStmt.raw(true)
  const rawRow = rawStmt.get("30")
  // @SuppressWarnings("implicit-truthiness")
  if (rawRow) {
    console.log("  Raw row: [0]=" + rawRow.get("0") + " [1]=" + rawRow.get("1") + " [2]=" + rawRow.get("2"))
  }

  // --- Pluck mode ---
  console.log("\n4. Pluck mode")
  const pluckStmt = db.prepare("SELECT name FROM users ORDER BY name")
  pluckStmt.pluck(true)
  const names = pluckStmt.all()
  console.log("  Names (" + names.length + "):")
  for (let i = 0; i < names.length; i++) {
    console.log("    " + names[i].get("name"))
  }

  // --- Iterate ---
  console.log("\n5. Iterate callback")
  db.prepare("SELECT id, name FROM users ORDER BY id").iterate((row: ResultRow) => {
    console.log("  Row " + row.get("id") + ": " + row.get("name"))
  })

  // --- Column metadata ---
  console.log("\n6. Column metadata")
  const metaStmt = db.prepare("SELECT id, name, age FROM users")
  const cols = metaStmt.columns()
  for (let i = 0; i < cols.length; i++) {
    const c = cols[i]
    console.log("  Column " + i + ": " + c.name + " (" + c.type + ")")
  }

  // --- Error handling ---
  console.log("\n7. Error handling")
  try {
    db.exec("INVALID SQL STATEMENT")
  } catch (e) {
    if (e instanceof SqliteError) {
      console.log("  Caught SqliteError: code=" + e.errorCode + ", msg=" + e.message + " (SQLITE_ERROR=" + SqliteErrorCode.SQLITE_ERROR + ")")
    }
  }

  // --- Close ---
  db.close()
  console.log("\n8. Database closed: " + !db.open)

  // --- File-based database ---
  console.log("\n9. File-based database")
  try {
    const fileDb = new Database("/tmp/arktsx-sqlite-demo.db")
    fileDb.exec("CREATE TABLE IF NOT EXISTS demo (key TEXT PRIMARY KEY, value TEXT)")
    const upsert = fileDb.prepare(
      "INSERT INTO demo (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value"
    )
    upsert.run("greeting", "Hello from arktsx.sqlite!")
    const val = fileDb.prepare("SELECT value FROM demo WHERE key = ?").pluck(true).get("greeting")
    // @SuppressWarnings("implicit-truthiness")
    console.log("  Read back: " + (val ? val.get("value") : "null"))
    fileDb.close()
  } catch (_e) {
    console.log("  File DB test skipped (may not have write permission)")
  }

  console.log("\n=== Demo complete ===")
}

main()
