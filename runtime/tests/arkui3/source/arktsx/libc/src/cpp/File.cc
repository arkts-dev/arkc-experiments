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

static void deleteFileHandle(FileHandle* handle) {
    delete handle;
}

KNativePointer impl_File_GetFinalizer() {
    return fnPtr<FileHandle>(&deleteFileHandle);
}
KOALA_INTEROP_DIRECT_0(File_GetFinalizer, KNativePointer)

// File.open(String path, i32 flags, optional i32 mode)
KNativePointer impl_File_Open(const KStringPtr& path, KInt flags, KInt mode) {
    std::string pathStr = kStringPtrToString(path);
    int fd;
    if (mode >= 0) {
        fd = open(pathStr.c_str(), flags, static_cast<mode_t>(mode));
    } else {
        fd = open(pathStr.c_str(), flags);
    }
    return reinterpret_cast<KNativePointer>(new FileHandle(fd, true));
}
KOALA_INTEROP_3(File_Open, KNativePointer, KStringPtr, KInt, KInt)

// File.fromFd(i32 fd)
KNativePointer impl_File_FromFd(KInt fd) {
    // Always create a FileHandle, even for invalid fds (-1)
    return reinterpret_cast<KNativePointer>(new FileHandle(fd, true));
}
KOALA_INTEROP_DIRECT_1(File_FromFd, KNativePointer, KInt)

// close()
KInt impl_File_Close(KNativePointer handle) {
    FileHandle* fh = getFileHandle(handle);
    if (!fh || fh->fd < 0) {
        return -1;
    }
    int fd = fh->fd;
    fh->fd = -1; // prevent double close in destructor
    int result = close(fd);
    return result == 0 ? 0 : -1;
}
KOALA_INTEROP_DIRECT_1(File_Close, KInt, KNativePointer)

// read(buffer buf, i64 count)
KLong impl_File_Read(KNativePointer handle, KInteropBuffer buf, KLong count) {
    FileHandle* fh = getFileHandle(handle);
    if (!fh || fh->fd < 0) {
        return -1;
    }
    if (count <= 0) {
        return 0;
    }
    // Ensure buffer size is at least count
    if (static_cast<size_t>(buf.length) < static_cast<size_t>(count)) {
        // buffer too small
        return -1;
    }
    ssize_t bytesRead = read(fh->fd, buf.data, static_cast<size_t>(count));
    return static_cast<KLong>(bytesRead);
}
KOALA_INTEROP_3(File_Read, KLong, KNativePointer, KInteropBuffer, KLong)

// write(buffer buf, i64 count)
KLong impl_File_Write(KNativePointer handle, KInteropBuffer buf, KLong count) {
    FileHandle* fh = getFileHandle(handle);
    if (!fh || fh->fd < 0) {
        return -1;
    }
    if (count <= 0) {
        return 0;
    }
    // Ensure buffer size is at least count
    if (static_cast<size_t>(buf.length) < static_cast<size_t>(count)) {
        // buffer too small
        return -1;
    }
    ssize_t bytesWritten = write(fh->fd, buf.data, static_cast<size_t>(count));
    return static_cast<KLong>(bytesWritten);
}
KOALA_INTEROP_3(File_Write, KLong, KNativePointer, KInteropBuffer, KLong)

// readPointer(pointer buf, i64 count)
KLong impl_File_ReadPointer(KNativePointer handle, KNativePointer buf, KLong count) {
    FileHandle* fh = getFileHandle(handle);
    if (!fh || fh->fd < 0) {
        return -1;
    }
    if (count <= 0) {
        return 0;
    }
    ssize_t bytesRead = read(fh->fd, reinterpret_cast<void*>(buf), static_cast<size_t>(count));
    return static_cast<KLong>(bytesRead);
}
KOALA_INTEROP_3(File_ReadPointer, KLong, KNativePointer, KNativePointer, KLong)

// writePointer(pointer buf, i64 count)
KLong impl_File_WritePointer(KNativePointer handle, KNativePointer buf, KLong count) {
    FileHandle* fh = getFileHandle(handle);
    if (!fh || fh->fd < 0) {
        return -1;
    }
    if (count <= 0) {
        return 0;
    }
    ssize_t bytesWritten = write(fh->fd, reinterpret_cast<const void*>(buf), static_cast<size_t>(count));
    return static_cast<KLong>(bytesWritten);
}
KOALA_INTEROP_3(File_WritePointer, KLong, KNativePointer, KNativePointer, KLong)

// seek(i64 offset, i32 whence)
KLong impl_File_Seek(KNativePointer handle, KLong offset, KInt whence) {
    FileHandle* fh = getFileHandle(handle);
    if (!fh || fh->fd < 0) {
        return -1;
    }
    off_t result = lseek(fh->fd, static_cast<off_t>(offset), whence);
    return static_cast<KLong>(result);
}
KOALA_INTEROP_DIRECT_3(File_Seek, KLong, KNativePointer, KLong, KInt)

// tell()
KLong impl_File_Tell(KNativePointer handle) {
    FileHandle* fh = getFileHandle(handle);
    if (!fh || fh->fd < 0) {
        return -1;
    }
    off_t pos = lseek(fh->fd, 0, SEEK_CUR);
    return static_cast<KLong>(pos);
}
KOALA_INTEROP_DIRECT_1(File_Tell, KLong, KNativePointer)

// truncate(i64 length)
KInt impl_File_Truncate(KNativePointer handle, KLong length) {
    FileHandle* fh = getFileHandle(handle);
    if (!fh || fh->fd < 0) {
        return -1;
    }
    int result = ftruncate(fh->fd, static_cast<off_t>(length));
    return result == 0 ? 0 : -1;
}
KOALA_INTEROP_2(File_Truncate, KInt, KNativePointer, KLong)

// sync()
KInt impl_File_Sync(KNativePointer handle) {
    FileHandle* fh = getFileHandle(handle);
    if (!fh || fh->fd < 0) {
        return -1;
    }
#ifdef KOALA_WINDOWS
    int result = _commit(fh->fd);
#else
    int result = fsync(fh->fd);
#endif
    return result == 0 ? 0 : -1;
}
KOALA_INTEROP_1(File_Sync, KInt, KNativePointer)

// stat() -> FileStat
void impl_File_Stat(KNativePointer handle, KInt buffer[23]) {
    FileHandle* fh = getFileHandle(handle);
    if (!fh || fh->fd < 0) {
        // Return FileStat with all zeros (indicates error)
        for (int i = 0; i < 23; i++) {
            buffer[i] = 0;
        }
        return;
    }

    struct stat st;
    int result = fstat(fh->fd, &st);
    if (result != 0) {
        // Return zeros on error
        for (int i = 0; i < 23; i++) {
            buffer[i] = 0;
        }
        return;
    }

    // Fill with real fstat values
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
KOALA_INTEROP_V2(File_Stat, KNativePointer, KInt*)

// dup()
KInt impl_File_Dup(KNativePointer handle) {
    FileHandle* fh = getFileHandle(handle);
    if (!fh || fh->fd < 0) {
        return -1;
    }
    int newFd = dup(fh->fd);
    return newFd;
}
KOALA_INTEROP_DIRECT_1(File_Dup, KInt, KNativePointer)

// getFd()
KInt impl_File_GetFd(KNativePointer handle) {
    FileHandle* fh = getFileHandle(handle);
    if (!fh) {
        return -1;
    }
    return fh->fd;
}
KOALA_INTEROP_DIRECT_1(File_GetFd, KInt, KNativePointer)