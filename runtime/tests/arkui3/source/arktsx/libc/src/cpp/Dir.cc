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

#include "libc-interop.h"

#ifdef KOALA_WINDOWS
#include <direct.h>
#define mkdir(path, mode) _mkdir(path)
#endif

static void deleteDirHandle(DirHandle* handle) {
    delete handle;
}

KNativePointer impl_Dir_GetFinalizer() {
    return fnPtr<DirHandle>(&deleteDirHandle);
}
KOALA_INTEROP_DIRECT_0(Dir_GetFinalizer, KNativePointer)

// Dir.opendir(String name)
KNativePointer impl_Dir_Opendir(const KStringPtr& name) {
    std::string nameStr = kStringPtrToString(name);
    DIR* dir = opendir(nameStr.c_str());
    if (!dir) {
        return nullptr;
    }
    return reinterpret_cast<KNativePointer>(new DirHandle(dir, true));
}
KOALA_INTEROP_1(Dir_Opendir, KNativePointer, KStringPtr)

// closedir()
KInt impl_Dir_Closedir(KNativePointer handle) {
    DirHandle* dh = getDirHandle(handle);
    if (!dh || !dh->dir) {
        return -1;
    }
    DIR* dir = dh->dir;
    dh->dir = nullptr; // prevent double close in destructor
    int result = closedir(dir);
    return result == 0 ? 0 : -1;
}
KOALA_INTEROP_DIRECT_1(Dir_Closedir, KInt, KNativePointer)

// readdir()
KStringPtr impl_Dir_Readdir(KNativePointer handle) {
    DirHandle* dh = getDirHandle(handle);
    if (!dh || !dh->dir) {
        return KStringPtr();
    }
    struct dirent* entry = readdir(dh->dir);
    if (!entry) {
        return KStringPtr(""); // end of directory
    }
    return KStringPtr(entry->d_name, strlen(entry->d_name), true);
}
KOALA_INTEROP_1(Dir_Readdir, KStringPtr, KNativePointer)

// readdir_type(pointer type) - placeholder
KStringPtr impl_Dir_Readdir_type(KNativePointer handle, KNativePointer type) {
    // Not implemented yet
    return KStringPtr();
}
KOALA_INTEROP_2(Dir_Readdir_type, KStringPtr, KNativePointer, KNativePointer)

// rewinddir()
void impl_Dir_Rewinddir(KNativePointer handle) {
    DirHandle* dh = getDirHandle(handle);
    if (!dh || !dh->dir) {
        return;
    }
    rewinddir(dh->dir);
}
KOALA_INTEROP_DIRECT_V1(Dir_Rewinddir, KNativePointer)

// mkdir(String path, i32 mode)
KInt impl_Dir_Mkdir(const KStringPtr& path, KInt mode) {
    std::string pathStr = kStringPtrToString(path);
    int result = mkdir(pathStr.c_str(), static_cast<mode_t>(mode));
    return result == 0 ? 0 : -1;
}
KOALA_INTEROP_2(Dir_Mkdir, KInt, KStringPtr, KInt)

// rmdir(String path)
KInt impl_Dir_Rmdir(const KStringPtr& path) {
    std::string pathStr = kStringPtrToString(path);
    int result = rmdir(pathStr.c_str());
    return result == 0 ? 0 : -1;
}
KOALA_INTEROP_1(Dir_Rmdir, KInt, KStringPtr)

// unlink(String path)
KInt impl_Dir_Unlink(const KStringPtr& path) {
    std::string pathStr = kStringPtrToString(path);
    int result = unlink(pathStr.c_str());
    return result == 0 ? 0 : -1;
}
KOALA_INTEROP_1(Dir_Unlink, KInt, KStringPtr)

// rename(String oldpath, String newpath)
KInt impl_Dir_Rename(const KStringPtr& oldpath, const KStringPtr& newpath) {
    std::string oldStr = kStringPtrToString(oldpath);
    std::string newStr = kStringPtrToString(newpath);
    int result = rename(oldStr.c_str(), newStr.c_str());
    return result == 0 ? 0 : -1;
}
KOALA_INTEROP_2(Dir_Rename, KInt, KStringPtr, KStringPtr)

// stat(String path) -> FileStat
void impl_Dir_Stat(const KStringPtr& path, KInt buffer[23]) {
    std::string pathStr = kStringPtrToString(path);
    struct stat st;
    int result = stat(pathStr.c_str(), &st);
    if (result != 0) {
        // Return zeros on error
        for (int i = 0; i < 23; i++) {
            buffer[i] = 0;
        }
        return;
    }

    // Fill with real stat values
    // dev (i64)
    buffer[0] = static_cast<int>(st.st_dev & 0xFFFFFFFF);
    buffer[1] = static_cast<int>((st.st_dev >> 32) & 0xFFFFFFFF);
    // ino (i64)
    buffer[2] = static_cast<int>(st.st_ino & 0xFFFFFFFF);
    buffer[3] = static_cast<int>((st.st_ino >> 32) & 0xFFFFFFFF);
    // mode (i32)
    buffer[4] = static_cast<int>(st.st_mode);
    // nlink (i64)
    buffer[5] = static_cast<int>(st.st_nlink & 0xFFFFFFFF);
    buffer[6] = static_cast<int>((static_cast<uint64_t>(st.st_nlink) >> 32) & 0xFFFFFFFF);
    // uid (i32)
    buffer[7] = static_cast<int>(st.st_uid);
    // gid (i32)
    buffer[8] = static_cast<int>(st.st_gid);
    // rdev (i64)
    buffer[9] = static_cast<int>(st.st_rdev & 0xFFFFFFFF);
    buffer[10] = static_cast<int>((st.st_rdev >> 32) & 0xFFFFFFFF);
    // size (i64)
    buffer[11] = static_cast<int>(st.st_size & 0xFFFFFFFF);
    buffer[12] = static_cast<int>((st.st_size >> 32) & 0xFFFFFFFF);
    // blksize (i64)
#ifdef KOALA_WINDOWS
    buffer[13] = 4096;
    buffer[14] = 0;
    size_t blocks = st.st_size / 512;
    buffer[15] = static_cast<int>(blocks);
    buffer[16] =  static_cast<int>((blocks >> 32) & 0xFFFFFFFF);
#else
    buffer[13] = static_cast<int>(st.st_blksize & 0xFFFFFFFF);
    buffer[14] = static_cast<int>((static_cast<uint64_t>(st.st_blksize) >> 32) & 0xFFFFFFFF);
    // blocks (i64)
    buffer[15] = static_cast<int>(st.st_blocks & 0xFFFFFFFF);
    buffer[16] = static_cast<int>((st.st_blocks >> 32) & 0xFFFFFFFF);
#endif
    // atime (i64) - seconds since epoch
    buffer[17] = static_cast<int>(st.st_atime & 0xFFFFFFFF);
    buffer[18] = static_cast<int>((st.st_atime >> 32) & 0xFFFFFFFF);
    // mtime (i64)
    buffer[19] = static_cast<int>(st.st_mtime & 0xFFFFFFFF);
    buffer[20] = static_cast<int>((st.st_mtime >> 32) & 0xFFFFFFFF);
    // ctime (i64)
    buffer[21] = static_cast<int>(st.st_ctime & 0xFFFFFFFF);
    buffer[22] = static_cast<int>((st.st_ctime >> 32) & 0xFFFFFFFF);
}
KOALA_INTEROP_V2(Dir_Stat, KStringPtr, KInt*)

// lstat(String path) -> FileStat
void impl_Dir_Lstat(const KStringPtr& path, KInt buffer[23]) {
    std::string pathStr = kStringPtrToString(path);
    struct stat st;
#ifdef KOALA_WINDOWS
    int result = stat(pathStr.c_str(), &st);
#else
    int result = lstat(pathStr.c_str(), &st);
#endif
    if (result != 0) {
        // Return zeros on error
        for (int i = 0; i < 23; i++) {
            buffer[i] = 0;
        }
        return;
    }

    // Fill with real lstat values
    // dev (i64)
    buffer[0] = static_cast<int>(st.st_dev & 0xFFFFFFFF);
    buffer[1] = static_cast<int>((st.st_dev >> 32) & 0xFFFFFFFF);
    // ino (i64)
    buffer[2] = static_cast<int>(st.st_ino & 0xFFFFFFFF);
    buffer[3] = static_cast<int>((st.st_ino >> 32) & 0xFFFFFFFF);
    // mode (i32)
    buffer[4] = static_cast<int>(st.st_mode);
    // nlink (i64)
    buffer[5] = static_cast<int>(st.st_nlink & 0xFFFFFFFF);
    buffer[6] = static_cast<int>((static_cast<uint64_t>(st.st_nlink) >> 32) & 0xFFFFFFFF);
    // uid (i32)
    buffer[7] = static_cast<int>(st.st_uid);
    // gid (i32)
    buffer[8] = static_cast<int>(st.st_gid);
    // rdev (i64)
    buffer[9] = static_cast<int>(st.st_rdev & 0xFFFFFFFF);
    buffer[10] = static_cast<int>((st.st_rdev >> 32) & 0xFFFFFFFF);
    // size (i64)
    buffer[11] = static_cast<int>(st.st_size & 0xFFFFFFFF);
    buffer[12] = static_cast<int>((st.st_size >> 32) & 0xFFFFFFFF);
#ifdef KOALA_WINDOWS
    buffer[13] = 4096;
    buffer[14] = 0;
    size_t blocks = st.st_size / 512;
    buffer[15] = static_cast<int>(blocks);
    buffer[16] =  static_cast<int>((blocks >> 32) & 0xFFFFFFFF);
#else
    // blksize (i64)
    buffer[13] = static_cast<int>(st.st_blksize & 0xFFFFFFFF);
    buffer[14] = static_cast<int>((static_cast<uint64_t>(st.st_blksize) >> 32) & 0xFFFFFFFF);
    // blocks (i64)
    buffer[15] = static_cast<int>(st.st_blocks & 0xFFFFFFFF);
    buffer[16] = static_cast<int>((st.st_blocks >> 32) & 0xFFFFFFFF);
#endif
    // atime (i64) - seconds since epoch
    buffer[17] = static_cast<int>(st.st_atime & 0xFFFFFFFF);
    buffer[18] = static_cast<int>((st.st_atime >> 32) & 0xFFFFFFFF);
    // mtime (i64)
    buffer[19] = static_cast<int>(st.st_mtime & 0xFFFFFFFF);
    buffer[20] = static_cast<int>((st.st_mtime >> 32) & 0xFFFFFFFF);
    // ctime (i64)
    buffer[21] = static_cast<int>(st.st_ctime & 0xFFFFFFFF);
    buffer[22] = static_cast<int>((st.st_ctime >> 32) & 0xFFFFFFFF);
}
KOALA_INTEROP_V2(Dir_Lstat, KStringPtr, KInt*)