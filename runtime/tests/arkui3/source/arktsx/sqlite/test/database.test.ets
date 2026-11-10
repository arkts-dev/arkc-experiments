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

import { Assert, suite, test } from "@koalaui/harness"
import { Database, SqliteError, ResultRow, PragmaOptions } from "arktsx.sqlite"
import { DirectBuffer } from "arktsx.io"

export function main(): void {
  suite("Database") {
    test("open and close in-memory database") {
      const db = new Database(":memory:")
      Assert.isTrue(db.open)
      Assert.isFalse(db.inTransaction)
      db.close()
      Assert.isFalse(db.open)
    }

    test("create table and insert with exec") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT)")
      db.exec("INSERT INTO test (name) VALUES ('Alice')")
      db.exec("INSERT INTO test (name) VALUES ('Bob')")

      const rows = db.prepare("SELECT id, name FROM test ORDER BY id").all()
      Assert.equal(rows.length, 2)
      Assert.equal(rows[0].get("id"), "1")
      Assert.equal(rows[0].get("name"), "Alice")
      Assert.equal(rows[1].get("id"), "2")
      Assert.equal(rows[1].get("name"), "Bob")
      db.close()
    }

    // #2: variadic params, #3: proper numeric binding
    test("insert with variadic params") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT, age INTEGER)")

      db.prepare("INSERT INTO test (name, age) VALUES (?, ?)").run("Alice", "30")
      db.prepare("INSERT INTO test (name, age) VALUES (?, ?)").run("Bob", "25")

      const rows = db.prepare("SELECT name, age FROM test ORDER BY id").all()
      Assert.equal(rows.length, 2)
      Assert.equal(rows[0].get("name"), "Alice")
      Assert.equal(rows[0].get("age"), "30")
      Assert.equal(rows[1].get("name"), "Bob")
      db.close()
    }

    // #2 + #5: zero-arg query
    test("query with get and variadic") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT)")
      db.prepare("INSERT INTO test (name) VALUES (?)").run("Alice")
      db.prepare("INSERT INTO test (name) VALUES (?)").run("Bob")

      const row = db.prepare("SELECT name FROM test WHERE name = ?").get("Alice")
      Assert.isTrue(row !== undefined)
      Assert.equal(row!.get("name"), "Alice")
      db.close()
    }

    // #5: zero-arg convenience
    test("all with zero args") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT)")
      db.prepare("INSERT INTO test (name) VALUES (?)").run("Alice")
      db.prepare("INSERT INTO test (name) VALUES (?)").run("Bob")

      const rows = db.prepare("SELECT id, name FROM test ORDER BY id").all()
      Assert.equal(rows.length, 2)
      db.close()
    }

    // #3: strings bind as TEXT — SQLite handles type affinity
    test("text binding with type affinity") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, age INTEGER)")
      db.prepare("INSERT INTO test (age) VALUES (?)").run("42")

      const row = db.prepare("SELECT age FROM test WHERE age = ?").get("42")
      Assert.isTrue(row !== undefined)
      Assert.equal(row!.get("age"), "42")
      db.close()
    }

    // #4: iterate with callback
    test("iterate over rows") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT)")
      db.prepare("INSERT INTO test (name) VALUES (?)").run("Alice")
      db.prepare("INSERT INTO test (name) VALUES (?)").run("Bob")

      let count = 0
      db.prepare("SELECT id, name FROM test ORDER BY id").iterate((row: ResultRow) => {
        count++
        const name = row.get("name")
        Assert.isTrue(name === "Alice" || name === "Bob")
      })
      Assert.equal(count, 2)
      db.close()
    }

    // #4: iterate with params
    test("iterate with params") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT)")
      db.prepare("INSERT INTO test (name) VALUES (?)").run("Alice")
      db.prepare("INSERT INTO test (name) VALUES (?)").run("Bob")

      db.prepare("SELECT name FROM test WHERE name = ?").iterate((row: ResultRow) => {
        Assert.equal(row.get("name"), "Alice")
      }, "Alice")
      db.close()
    }

    test("transactions commit") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT)")

      const insert = db.transaction(() => {
        db.prepare("INSERT INTO test (name) VALUES (?)").run("Alice")
        db.prepare("INSERT INTO test (name) VALUES (?)").run("Bob")
      })
      insert()

      const rows = db.prepare("SELECT * FROM test").all()
      Assert.equal(rows.length, 2)
      db.close()
    }

    test("transactions roll back on error") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT)")

      try {
        const bad = db.transaction(() => {
          db.prepare("INSERT INTO test (name) VALUES (?)").run("Alice")
          throw new Error("boom")
        })
        bad()
      } catch (_e) { }

      const rows = db.prepare("SELECT * FROM test").all()
      Assert.equal(rows.length, 0)
      db.close()
    }

    test("throw SqliteError on bad SQL") {
      const db = new Database(":memory:")
      try {
        db.exec("CREATE TABLE")
        Assert.isTrue(false)
      } catch (e) {
        Assert.isTrue(e instanceof SqliteError)
      }
      db.close()
    }

    test("throw SqliteError on parameter mismatch") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT, age INTEGER)")
      const stmt = db.prepare("INSERT INTO test (name, age) VALUES (?, ?)")

      try {
        stmt.run("too-few")  // 2 params expected, 1 given
        Assert.isTrue(false)
      } catch (e) {
        Assert.isTrue(e instanceof SqliteError)
      }

      try {
        stmt.run("too", "many", "args")  // 2 params expected, 3 given
        Assert.isTrue(false)
      } catch (e) {
        Assert.isTrue(e instanceof SqliteError)
      }
      db.close()
    }

    test("raw mode") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT)")
      db.prepare("INSERT INTO test (name) VALUES (?)").run("X")

      const stmt = db.prepare("SELECT id, name FROM test")
      stmt.raw(true)
      const row = stmt.get()
      Assert.isTrue(row !== undefined)
      Assert.equal(row!.get("0"), "1")
      Assert.equal(row!.get("1"), "X")
      db.close()
    }

    test("pluck mode") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT)")
      db.prepare("INSERT INTO test (name) VALUES (?)").run("X")

      const stmt = db.prepare("SELECT name FROM test")
      stmt.pluck(true)
      const row = stmt.get()
      Assert.isTrue(row !== undefined)
      Assert.equal(row!.get("name"), "X")
      db.close()
    }

    test("column metadata") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, name TEXT)")
      const cols = db.prepare("SELECT id, name FROM test").columns()
      Assert.equal(cols.length, 2)
      db.close()
    }

    test("pragma with simple mode") {
      const db = new Database(":memory:")
      const rows = db.pragma("PRAGMA page_size") as ResultRow[]
      Assert.isTrue(rows.length > 0)

      const opts: PragmaOptions = { simple: true }
      const simple = db.pragma("PRAGMA page_size", opts) as String
      Assert.isTrue(simple.length > 0)
      db.close()
    }

    test("DirectBuffer blob roundtrip") {
      const db = new Database(":memory:")
      db.exec("CREATE TABLE test (id INTEGER PRIMARY KEY, data BLOB)")

      // Create and insert first blob via managed bindBlob
      const buf = new DirectBuffer(4)
      buf.writeInt32(0, 42)
      const stmt = db.prepare("INSERT INTO test (data) VALUES (?)")
      stmt.bindBlob(1, buf)
      stmt.run()
      buf.close()

      // Second blob via managed bindBlob
      const buf2 = new DirectBuffer(3)
      buf2.writeInt8(0, 0x01)
      buf2.writeInt8(1, 0x02)
      buf2.writeInt8(2, 0x03)
      const stmt2 = db.prepare("INSERT INTO test (data) VALUES (?)")
      stmt2.bindBlob(1, buf2)
      stmt2.run()
      buf2.close()

      // Verify via SQLite hex()
      const rows = db.prepare("SELECT id, length(data) as len, hex(data) as hex FROM test ORDER BY id").all()
      Assert.equal(rows.length, 2)
      Assert.equal(rows[0].get("len"), "4")
      Assert.equal(rows[0].get("hex"), "2A000000")
      Assert.equal(rows[1].get("len"), "3")
      Assert.equal(rows[1].get("hex"), "010203")
      db.close()
    }

    test("file-backed database") {
      const dbPath: String = "/tmp/arktsx-sqlite-test.db"

      const db = new Database(dbPath)
      db.exec("CREATE TABLE IF NOT EXISTS test (id INTEGER PRIMARY KEY, value TEXT)")
      const stmt = db.prepare("INSERT INTO test (value) VALUES (?)")
      stmt.run("persistent")
      stmt.run("data")

      const rows = db.prepare("SELECT value FROM test ORDER BY id").all()
      Assert.equal(rows.length, 2)
      Assert.equal(rows[0].get("value"), "persistent")
      Assert.equal(rows[1].get("value"), "data")
      db.close()

      // Reopen and verify data persists
      const db2 = new Database(dbPath)
      const r = db2.prepare("SELECT value FROM test WHERE id = ?").get("1")
      Assert.isTrue(r !== undefined)
      Assert.equal(r!.get("value"), "persistent")

      // Cleanup
      db2.exec("DROP TABLE IF EXISTS test")
      db2.close()
    }

    test("create database in non-existent directory") {
      // Test creating database in deeply nested non-existent directory
      const dbPath: String = "/tmp/${Date.now()}/arktsx/sqlite/test/nested/deep/file.db"

      const db = new Database(dbPath)
      db.exec("CREATE TABLE IF NOT EXISTS test (id INTEGER PRIMARY KEY, value TEXT)")
      const stmt = db.prepare("INSERT INTO test (value) VALUES (?)")
      stmt.run("nested")
      stmt.run("directory")

      const rows = db.prepare("SELECT value FROM test ORDER BY id").all()
      Assert.equal(rows.length, 2)
      Assert.equal(rows[0].get("value"), "nested")
      Assert.equal(rows[1].get("value"), "directory")
      db.close()

      // Verify database file was created and persists
      const db2 = new Database(dbPath)
      const r = db2.prepare("SELECT value FROM test WHERE id = ?").get("1")
      Assert.isTrue(r !== undefined)
      Assert.equal(r!.get("value"), "nested")

      // Cleanup
      db2.exec("DROP TABLE IF EXISTS test")
      db2.close()
    }
  }
}
