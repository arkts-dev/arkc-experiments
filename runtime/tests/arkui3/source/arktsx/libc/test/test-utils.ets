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

// File open flags (from fcntl.h)
export namespace OpenFlags {
    // Access modes (choose one)
    export const O_RDONLY: int = 0
    export const O_WRONLY: int = 1
    export const O_RDWR: int = 2

    // Creation and status flags (can be OR'd)
    export const O_CREAT: int = 64
    export const O_EXCL: int = 128
    export const O_NOCTTY: int = 256
    export const O_TRUNC: int = 512
    export const O_APPEND: int = 1024
    export const O_NONBLOCK: int = 2048
    export const O_SYNC: int = 4096
    export const O_ASYNC: int = 8192
    export const O_DIRECT: int = 16384
    export const O_DIRECTORY: int = 65536
    export const O_NOFOLLOW: int = 131072
    export const O_CLOEXEC: int = 524288

    // File sealing (Linux-specific)
    export const O_TMPFILE: int = 4259840
}

// Seek flags (from unistd.h)
export namespace SeekFlags {
    export const SEEK_SET: int = 0
    export const SEEK_CUR: int = 1
    export const SEEK_END: int = 2
}

// File mode/permission bits (from stat.h)
export namespace FileMode {
    // Permission bits
    export const S_IRWXU: int = 448    // 0700 - user (owner) read, write, execute
    export const S_IRUSR: int = 256    // 0400 - user read permission
    export const S_IWUSR: int = 128    // 0200 - user write permission
    export const S_IXUSR: int = 64     // 0100 - user execute permission
    export const S_IRWXG: int = 56     // 0070 - group read, write, execute
    export const S_IRGRP: int = 32     // 0040 - group read permission
    export const S_IWGRP: int = 16     // 0020 - group write permission
    export const S_IXGRP: int = 8      // 0010 - group execute permission
    export const S_IRWXO: int = 7      // 0007 - others read, write, execute
    export const S_IROTH: int = 4      // 0004 - others read permission
    export const S_IWOTH: int = 2      // 0002 - others write permission
    export const S_IXOTH: int = 1      // 0001 - others execute permission

    // Special mode bits
    export const S_ISUID: int = 2048   // 04000 - set user ID on execution
    export const S_ISGID: int = 1024   // 02000 - set group ID on execution
    export const S_ISVTX: int = 512    // 01000 - sticky bit
}

// Standard file descriptors
export namespace StdFd {
    export const STDIN_FILENO: int = 0
    export const STDOUT_FILENO: int = 1
    export const STDERR_FILENO: int = 2
}

// Standard I/O modes (for fopen)
export namespace StdioMode {
    export const READ: String = "r"
    export const WRITE: String = "w"
    export const APPEND: String = "a"
    export const READ_PLUS: String = "r+"
    export const WRITE_PLUS: String = "w+"
    export const APPEND_PLUS: String = "a+"
    export const READ_BINARY: String = "rb"
    export const WRITE_BINARY: String = "wb"
    export const APPEND_BINARY: String = "ab"
    export const READ_PLUS_BINARY: String = "r+b"
    export const WRITE_PLUS_BINARY: String = "w+b"
    export const APPEND_PLUS_BINARY: String = "a+b"
}
