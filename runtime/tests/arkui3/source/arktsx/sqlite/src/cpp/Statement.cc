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
static void deleteStatement(SqliteStatementState* s) { delete s; }
KNativePointer impl_SqliteStatement_GetFinalizer() {
    return fnPtr<SqliteStatementState>(&deleteStatement);
}
KOALA_INTEROP_DIRECT_0(SqliteStatement_GetFinalizer, KNativePointer)

// ---------------------------------------------------------------------------
// prepare(sql)
// ---------------------------------------------------------------------------
KInt impl_SqliteStatement_Prepare(KNativePointer self, const KStringPtr& sql) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->db) return -1;

    s->finalizeStmt();

    std::string sqlStr = kStringPtrToString(sql);
    const char* tail = nullptr;
    int rc = sqlite3_prepare_v2(s->db, sqlStr.c_str(), (int)sqlStr.length(), &s->stmt, &tail);
    return rc;
}
KOALA_INTEROP_2(SqliteStatement_Prepare, KInt, KNativePointer, KStringPtr)

// ---------------------------------------------------------------------------
// step()
// ---------------------------------------------------------------------------
KInt impl_SqliteStatement_Step(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return -1;
    return sqlite3_step(s->stmt);
}
KOALA_INTEROP_DIRECT_1(SqliteStatement_Step, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// reset()
// ---------------------------------------------------------------------------
void impl_SqliteStatement_Reset(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return;
    sqlite3_reset(s->stmt);
}
KOALA_INTEROP_DIRECT_V1(SqliteStatement_Reset, KNativePointer)

// ---------------------------------------------------------------------------
// finalize()
// ---------------------------------------------------------------------------
void impl_SqliteStatement_Finalize(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s) return;
    s->finalizeStmt();
}
KOALA_INTEROP_DIRECT_V1(SqliteStatement_Finalize, KNativePointer)

// ---------------------------------------------------------------------------
// errmsg() — uses sqlite3_db_handle to get db from the prepared statement
// ---------------------------------------------------------------------------
KStringPtr impl_SqliteStatement_Errmsg(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s) return KStringPtr("");
    sqlite3* db = s->stmt ? sqlite3_db_handle(s->stmt) : s->db;
    if (!db) return KStringPtr("");
    const char* msg = sqlite3_errmsg(db);
    if (!msg) return KStringPtr("");
    return KStringPtr(msg, strlen(msg), true);
}
KOALA_INTEROP_1(SqliteStatement_Errmsg, KStringPtr, KNativePointer)

// ---------------------------------------------------------------------------
// bindNull(index)
// ---------------------------------------------------------------------------
void impl_SqliteStatement_BindNull(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return;
    sqlite3_bind_null(s->stmt, index);
}
KOALA_INTEROP_DIRECT_V2(SqliteStatement_BindNull, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// bindInt(index, value)
// ---------------------------------------------------------------------------
void impl_SqliteStatement_BindInt(KNativePointer self, KInt index, KLong value) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return;
    sqlite3_bind_int64(s->stmt, index, (sqlite3_int64)value);
}
KOALA_INTEROP_DIRECT_V3(SqliteStatement_BindInt, KNativePointer, KInt, KLong)

// ---------------------------------------------------------------------------
// bindDouble(index, value)
// ---------------------------------------------------------------------------
void impl_SqliteStatement_BindDouble(KNativePointer self, KInt index, KDouble value) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return;
    sqlite3_bind_double(s->stmt, index, value);
}
KOALA_INTEROP_DIRECT_V3(SqliteStatement_BindDouble, KNativePointer, KInt, KDouble)

// ---------------------------------------------------------------------------
// bindText(index, value)
// ---------------------------------------------------------------------------
void impl_SqliteStatement_BindText(KNativePointer self, KInt index, const KStringPtr& value) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return;
    std::string str = kStringPtrToString(value);
    int rc = sqlite3_bind_text(s->stmt, index, str.c_str(), (int)str.length(), SQLITE_TRANSIENT);
    if (rc != SQLITE_OK) {
        // bind failed — log and continue
    }
}
KOALA_INTEROP_V3(SqliteStatement_BindText, KNativePointer, KInt, KStringPtr)

// ---------------------------------------------------------------------------
// bindBlob(index, data, length)
// ---------------------------------------------------------------------------
KInt impl_SqliteStatement_BindBlob(KNativePointer self, KInt index, KNativePointer data, KInt length) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return -1;
    return sqlite3_bind_blob(s->stmt, index, reinterpret_cast<const void*>(data), length, SQLITE_TRANSIENT);
}
KOALA_INTEROP_DIRECT_4(SqliteStatement_BindBlob, KInt, KNativePointer, KInt, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// columnCount()
// ---------------------------------------------------------------------------
KInt impl_SqliteStatement_ColumnCount(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return 0;
    return sqlite3_column_count(s->stmt);
}
KOALA_INTEROP_DIRECT_1(SqliteStatement_ColumnCount, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// columnType(index)
// ---------------------------------------------------------------------------
KInt impl_SqliteStatement_ColumnType(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return 0;
    return sqlite3_column_type(s->stmt, index);
}
KOALA_INTEROP_DIRECT_2(SqliteStatement_ColumnType, KInt, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// columnInt(index)
// ---------------------------------------------------------------------------
KLong impl_SqliteStatement_ColumnInt(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return 0;
    return (KLong)sqlite3_column_int64(s->stmt, index);
}
KOALA_INTEROP_DIRECT_2(SqliteStatement_ColumnInt, KLong, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// columnDouble(index)
// ---------------------------------------------------------------------------
KDouble impl_SqliteStatement_ColumnDouble(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return 0.0;
    return sqlite3_column_double(s->stmt, index);
}
KOALA_INTEROP_DIRECT_2(SqliteStatement_ColumnDouble, KDouble, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// columnText(index)
// ---------------------------------------------------------------------------
KStringPtr impl_SqliteStatement_ColumnText(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return KStringPtr("");
    const char* text = reinterpret_cast<const char*>(sqlite3_column_text(s->stmt, index));
    if (!text) return KStringPtr("");
    int bytes = sqlite3_column_bytes(s->stmt, index);
    return KStringPtr(text, bytes, true);
}
KOALA_INTEROP_2(SqliteStatement_ColumnText, KStringPtr, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// columnBytes(index)
// ---------------------------------------------------------------------------
KInt impl_SqliteStatement_ColumnBytes(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return 0;
    return sqlite3_column_bytes(s->stmt, index);
}
KOALA_INTEROP_DIRECT_2(SqliteStatement_ColumnBytes, KInt, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// columnBlob(index) — returns raw pointer to blob data (const void*)
// ---------------------------------------------------------------------------
KNativePointer impl_SqliteStatement_ColumnBlob(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return nullptr;
    return const_cast<KNativePointer>(sqlite3_column_blob(s->stmt, index));
}
KOALA_INTEROP_DIRECT_2(SqliteStatement_ColumnBlob, KNativePointer, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// columnName(index)
// ---------------------------------------------------------------------------
KStringPtr impl_SqliteStatement_ColumnName(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return KStringPtr("");
    const char* name = sqlite3_column_name(s->stmt, index);
    if (!name) return KStringPtr("");
    return KStringPtr(name, strlen(name), true);
}
KOALA_INTEROP_2(SqliteStatement_ColumnName, KStringPtr, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// columnDeclaredType(index)
// ---------------------------------------------------------------------------
KStringPtr impl_SqliteStatement_ColumnDeclaredType(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return KStringPtr("");
    const char* type = sqlite3_column_decltype(s->stmt, index);
    if (!type) return KStringPtr("");
    return KStringPtr(type, strlen(type), true);
}
KOALA_INTEROP_2(SqliteStatement_ColumnDeclaredType, KStringPtr, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// columnTableName(index)
// ---------------------------------------------------------------------------
KStringPtr impl_SqliteStatement_ColumnTableName(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return KStringPtr("");
    const char* name = sqlite3_column_table_name(s->stmt, index);
    if (!name) return KStringPtr("");
    return KStringPtr(name, strlen(name), true);
}
KOALA_INTEROP_2(SqliteStatement_ColumnTableName, KStringPtr, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// columnDatabaseName(index)
// ---------------------------------------------------------------------------
KStringPtr impl_SqliteStatement_ColumnDatabaseName(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return KStringPtr("");
    const char* name = sqlite3_column_database_name(s->stmt, index);
    if (!name) return KStringPtr("");
    return KStringPtr(name, strlen(name), true);
}
KOALA_INTEROP_2(SqliteStatement_ColumnDatabaseName, KStringPtr, KNativePointer, KInt)

// ---------------------------------------------------------------------------
// isReadOnly()
// ---------------------------------------------------------------------------
KInt impl_SqliteStatement_IsReadOnly(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return 1;
    return sqlite3_stmt_readonly(s->stmt) ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(SqliteStatement_IsReadOnly, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// getSql()
// ---------------------------------------------------------------------------
KStringPtr impl_SqliteStatement_GetSql(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return KStringPtr("");
    const char* sql = sqlite3_sql(s->stmt);
    if (!sql) return KStringPtr("");
    return KStringPtr(sql, strlen(sql), true);
}
KOALA_INTEROP_1(SqliteStatement_GetSql, KStringPtr, KNativePointer)

// ---------------------------------------------------------------------------
// paramCount()
// ---------------------------------------------------------------------------
KInt impl_SqliteStatement_ParamCount(KNativePointer self) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return 0;
    return sqlite3_bind_parameter_count(s->stmt);
}
KOALA_INTEROP_DIRECT_1(SqliteStatement_ParamCount, KInt, KNativePointer)

// ---------------------------------------------------------------------------
// paramName(index)
// ---------------------------------------------------------------------------
KStringPtr impl_SqliteStatement_ParamName(KNativePointer self, KInt index) {
    auto* s = reinterpret_cast<SqliteStatementState*>(self);
    if (!s || !s->stmt) return KStringPtr("");
    const char* name = sqlite3_bind_parameter_name(s->stmt, index);
    if (!name) return KStringPtr("");
    return KStringPtr(name, strlen(name), true);
}
KOALA_INTEROP_2(SqliteStatement_ParamName, KStringPtr, KNativePointer, KInt)
