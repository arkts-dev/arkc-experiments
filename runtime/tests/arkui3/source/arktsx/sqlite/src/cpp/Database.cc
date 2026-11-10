/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#include "sqlite-interop.h"

// ---------------------------------------------------------------------------
// Finalizer
// ---------------------------------------------------------------------------
static void deleteDatabase(SqliteDatabaseState* s) { delete s; }
KNativePointer impl_SqliteDatabase_GetFinalizer() {
    return fnPtr<SqliteDatabaseState>(&deleteDatabase);
}
KOALA_INTEROP_DIRECT_0(SqliteDatabase_GetFinalizer, KNativePointer)

// ---------------------------------------------------------------------------
// static create()
// ---------------------------------------------------------------------------
KNativePointer impl_SqliteDatabase_Create() {
    return reinterpret_cast<KNativePointer>(new SqliteDatabaseState());
}
KOALA_INTEROP_DIRECT_0(SqliteDatabase_Create, KNativePointer)

// ---------------------------------------------------------------------------
// open(path, flags)
// ---------------------------------------------------------------------------
KInt impl_SqliteDatabase_Open(KNativePointer self, const KStringPtr& path, KInt flags) {
    auto* s = reinterpret_cast<SqliteDatabaseState*>(self);
    if (!s) return -1;

    s->closeDb();

    std::string pathStr = kStringPtrToString(path);
    int rc = sqlite3_open_v2(pathStr.c_str(), &s->db, flags, nullptr);
    if (rc != SQLITE_OK) {
        if (s->db) {
            s->lastError = sqlite3_errmsg(s->db);
        } else {
            s->lastError = "failed to allocate database handle";
        }
    } else {
        s->lastError.clear();
    }
    return rc;
}
KOALA_INTEROP_3(SqliteDatabase_Open, KInt, KNativePointer, KStringPtr, KInt)

// ---------------------------------------------------------------------------
// close()
// ---------------------------------------------------------------------------
void impl_SqliteDatabase_Close(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteDatabaseState*>(self);
    if (!s) return;
    s->closeDb();
}
KOALA_INTEROP_DIRECT_V1(SqliteDatabase_Close, KNativePointer)

// ---------------------------------------------------------------------------
// exec(sql)
// ---------------------------------------------------------------------------
KInt impl_SqliteDatabase_Exec(KNativePointer self, const KStringPtr& sql) {
    auto* s = reinterpret_cast<SqliteDatabaseState*>(self);
    if (!s || !s->db) return -1;

    std::string sqlStr = kStringPtrToString(sql);
    char* errMsg = nullptr;
    int rc = sqlite3_exec(s->db, sqlStr.c_str(), nullptr, nullptr, &errMsg);
    if (rc != SQLITE_OK && errMsg) {
        s->lastError = errMsg;
        sqlite3_free(errMsg);
    } else {
        s->lastError.clear();
    }
    return rc;
}
KOALA_INTEROP_2(SqliteDatabase_Exec, KInt, KNativePointer, KStringPtr)

// ---------------------------------------------------------------------------
// prepare(sql) — creates SqliteStatementState, prepares SQL, returns it
// ---------------------------------------------------------------------------
KNativePointer impl_SqliteDatabase_Prepare(KNativePointer self, const KStringPtr& sql) {
    auto* s = reinterpret_cast<SqliteDatabaseState*>(self);
    if (!s || !s->db) return nullptr;

    auto* st = new SqliteStatementState();
    st->db = s->db;

    std::string sqlStr = kStringPtrToString(sql);
    const char* tail = nullptr;
    int rc = sqlite3_prepare_v2(st->db, sqlStr.c_str(), (int)sqlStr.length(), &st->stmt, &tail);
    if (rc != SQLITE_OK) {
        s->lastError = sqlite3_errmsg(s->db);
        delete st;
        return nullptr;
    }
    return reinterpret_cast<KNativePointer>(st);
}
KOALA_INTEROP_2(SqliteDatabase_Prepare, KNativePointer, KNativePointer, KStringPtr)

// ---------------------------------------------------------------------------
// lastInsertRowid()
// ---------------------------------------------------------------------------
KLong impl_SqliteDatabase_LastInsertRowid(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteDatabaseState*>(self);
    if (!s || !s->db) return 0;
    return sqlite3_last_insert_rowid(s->db);
}
KOALA_INTEROP_DIRECT_1(SqliteDatabase_LastInsertRowid, KLong, KNativePointer)

// ---------------------------------------------------------------------------
// changes()
// ---------------------------------------------------------------------------
KInt impl_SqliteDatabase_Changes(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteDatabaseState*>(self);
    if (!s || !s->db) return 0;
    return sqlite3_changes(s->db);
}
KOALA_INTEROP_DIRECT_1(SqliteDatabase_Changes, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// totalChanges()
// ---------------------------------------------------------------------------
KInt impl_SqliteDatabase_TotalChanges(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteDatabaseState*>(self);
    if (!s || !s->db) return 0;
    return sqlite3_total_changes(s->db);
}
KOALA_INTEROP_DIRECT_1(SqliteDatabase_TotalChanges, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// errmsg()
// ---------------------------------------------------------------------------
KStringPtr impl_SqliteDatabase_Errmsg(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteDatabaseState*>(self);
    if (!s) return KStringPtr("");

    if (!s->db) {
        return stringToKStringPtr(s->lastError);
    }
    const char* msg = sqlite3_errmsg(s->db);
    if (!msg) return KStringPtr("");
    return KStringPtr(msg, strlen(msg), true);
}
KOALA_INTEROP_1(SqliteDatabase_Errmsg, KStringPtr, KNativePointer)

// ---------------------------------------------------------------------------
// setBusyTimeout(ms)
// ---------------------------------------------------------------------------
void impl_SqliteDatabase_SetBusyTimeout(KNativePointer self, KInt ms) {
    auto* s = reinterpret_cast<SqliteDatabaseState*>(self);
    if (!s || !s->db) return;
    sqlite3_busy_timeout(s->db, ms);
}
KOALA_INTEROP_DIRECT_V2(SqliteDatabase_SetBusyTimeout, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// isAutoCommit()
// ---------------------------------------------------------------------------
KInt impl_SqliteDatabase_IsAutoCommit(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteDatabaseState*>(self);
    if (!s || !s->db) return 1;
    return sqlite3_get_autocommit(s->db);
}
KOALA_INTEROP_DIRECT_1(SqliteDatabase_IsAutoCommit, KInt, KNativePointer)
