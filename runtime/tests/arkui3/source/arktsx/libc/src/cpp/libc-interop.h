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

#ifndef LIBC_INTEROP_H
#define LIBC_INTEROP_H

#include <cerrno>
#include <cstdio>
#include <cstring>
#include <stdlib.h>
#include <unistd.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <dirent.h>

#include "koala-types.h"
#include "common-interop.h"
#include "interop-logging.h"
#include "callback-resource.h"

// API kind for libc module
static const int LIBC_API_KIND = 12;

// Type conversions
inline KStringPtr stringToKStringPtr(const std::string& str) {
    return KStringPtr(str.c_str(), str.length(), true);
}

inline std::string kStringPtrToString(const KStringPtr& str) {
    if (str.isNull()) return std::string();
    return std::string(str.c_str(), str.length());
}

// Wrapper structure for file descriptor
struct FileHandle {
    int fd;
    bool owned;

    FileHandle(int fd = -1, bool owned = true) : fd(fd), owned(owned) {}
    ~FileHandle() {
        if (owned && fd >= 0) {
            close(fd);
        }
    }
};

// Wrapper structure for FILE* stream
struct StdioHandle {
    FILE* file;
    bool owned;

    StdioHandle(FILE* file = nullptr, bool owned = true) : file(file), owned(owned) {}
    ~StdioHandle() {
        if (owned && file) {
            fclose(file);
        }
    }
};

// Wrapper structure for DIR* directory stream
struct DirHandle {
    DIR* dir;
    bool owned;

    DirHandle(DIR* dir = nullptr, bool owned = true) : dir(dir), owned(owned) {}
    ~DirHandle() {
        if (owned && dir) {
            closedir(dir);
        }
    }
};

// Helper functions to get handles from KNativePointer
static FileHandle* getFileHandle(KNativePointer handle) {
    return reinterpret_cast<FileHandle*>(handle);
}

static StdioHandle* getStdioHandle(KNativePointer handle) {
    return reinterpret_cast<StdioHandle*>(handle);
}

static DirHandle* getDirHandle(KNativePointer handle) {
    return reinterpret_cast<DirHandle*>(handle);
}

#endif // LIBC_INTEROP_H