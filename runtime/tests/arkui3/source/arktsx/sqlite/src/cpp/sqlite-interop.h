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

#ifndef SQLITE_INTEROP_H
#define SQLITE_INTEROP_H

#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <string>

#include "sqlite3.h"
#include "koala-types.h"
#include "common-interop.h"
#include "interop-logging.h"
#include "callback-resource.h"

// ---------------------------------------------------------------------------
// Type conversions
// ---------------------------------------------------------------------------
inline KStringPtr stringToKStringPtr(const std::string& str) {
    return KStringPtr(str.c_str(), str.length(), true);
}

inline std::string kStringPtrToString(const KStringPtr& str) {
    if (str.isNull()) return std::string();
    return std::string(str.c_str(), str.length());
}

// ---------------------------------------------------------------------------
// SqliteDatabaseState
// ---------------------------------------------------------------------------
struct SqliteDatabaseState {
    sqlite3* db{nullptr};
    std::string lastError;

    void closeDb(bool fromDestructor = false) {
        if (db) {
            sqlite3_close_v2(db);
            db = nullptr;
        }
    }

    ~SqliteDatabaseState() { closeDb(true); }
};

// ---------------------------------------------------------------------------
// SqliteStatementState
// ---------------------------------------------------------------------------
struct SqliteStatementState {
    sqlite3* db{nullptr};
    sqlite3_stmt* stmt{nullptr};

    void finalizeStmt() {
        if (stmt) {
            sqlite3_finalize(stmt);
            stmt = nullptr;
        }
    }

    ~SqliteStatementState() { finalizeStmt(); }
};

#endif // SQLITE_INTEROP_H
