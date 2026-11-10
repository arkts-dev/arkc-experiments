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

static void deleteStdioHandle(StdioHandle* handle) {
    delete handle;
}

KNativePointer impl_Stdio_GetFinalizer() {
    return fnPtr<StdioHandle>(&deleteStdioHandle);
}
KOALA_INTEROP_DIRECT_0(Stdio_GetFinalizer, KNativePointer)

// Stdio.fopen(String filename, String mode)
KNativePointer impl_Stdio_Fopen(const KStringPtr& filename, const KStringPtr& mode) {
    std::string filenameStr = kStringPtrToString(filename);
    std::string modeStr = kStringPtrToString(mode);
    FILE* file = fopen(filenameStr.c_str(), modeStr.c_str());
    if (!file) {
        return nullptr;
    }
    return reinterpret_cast<KNativePointer>(new StdioHandle(file, true));
}
KOALA_INTEROP_2(Stdio_Fopen, KNativePointer, KStringPtr, KStringPtr)

// Stdio.fromFile(pointer file)
KNativePointer impl_Stdio_FromFile(KNativePointer file) {
    FILE* f = reinterpret_cast<FILE*>(file);
    if (!f) {
        return nullptr;
    }
    return reinterpret_cast<KNativePointer>(new StdioHandle(f, true));
}
KOALA_INTEROP_DIRECT_1(Stdio_FromFile, KNativePointer, KNativePointer)

// fclose()
KInt impl_Stdio_Fclose(KNativePointer handle) {
    StdioHandle* sh = getStdioHandle(handle);
    if (!sh || !sh->file) {
        return EOF;
    }
    FILE* f = sh->file;
    sh->file = nullptr; // prevent double close in destructor
    int result = fclose(f);
    return result == 0 ? 0 : EOF;
}
KOALA_INTEROP_DIRECT_1(Stdio_Fclose, KInt, KNativePointer)

// fread(buffer ptr, i64 size, i64 count)
KLong impl_Stdio_Fread(KNativePointer handle, KInteropBuffer ptr, KLong size, KLong count) {
    StdioHandle* sh = getStdioHandle(handle);
    if (!sh || !sh->file) {
        return 0;
    }
    if (size <= 0 || count <= 0) {
        return 0;
    }
    size_t total = static_cast<size_t>(size) * static_cast<size_t>(count);
    if (static_cast<size_t>(ptr.length) < total) {
        // buffer too small, treat as error
        return 0;
    }
    size_t result = fread(ptr.data, static_cast<size_t>(size), static_cast<size_t>(count), sh->file);
    return static_cast<KLong>(result);
}
KOALA_INTEROP_4(Stdio_Fread, KLong, KNativePointer, KInteropBuffer, KLong, KLong)

// fwrite(buffer ptr, i64 size, i64 count)
KLong impl_Stdio_Fwrite(KNativePointer handle, KInteropBuffer ptr, KLong size, KLong count) {
    StdioHandle* sh = getStdioHandle(handle);
    if (!sh || !sh->file) {
        return 0;
    }
    if (size <= 0 || count <= 0) {
        return 0;
    }
    size_t total = static_cast<size_t>(size) * static_cast<size_t>(count);
    if (static_cast<size_t>(ptr.length) < total) {
        // buffer too small, treat as error
        return 0;
    }
    size_t result = fwrite(ptr.data, static_cast<size_t>(size), static_cast<size_t>(count), sh->file);
    return static_cast<KLong>(result);
}
KOALA_INTEROP_4(Stdio_Fwrite, KLong, KNativePointer, KInteropBuffer, KLong, KLong)

// fseek(i64 offset, i32 whence)
KInt impl_Stdio_Fseek(KNativePointer handle, KLong offset, KInt whence) {
    StdioHandle* sh = getStdioHandle(handle);
    if (!sh || !sh->file) {
        return EOF;
    }
    int result = fseek(sh->file, static_cast<long>(offset), whence);
    return result == 0 ? 0 : EOF;
}
KOALA_INTEROP_DIRECT_3(Stdio_Fseek, KInt, KNativePointer, KLong, KInt)

// ftell()
KLong impl_Stdio_Ftell(KNativePointer handle) {
    StdioHandle* sh = getStdioHandle(handle);
    if (!sh || !sh->file) {
        return -1;
    }
    long pos = ftell(sh->file);
    return static_cast<KLong>(pos);
}
KOALA_INTEROP_DIRECT_1(Stdio_Ftell, KLong, KNativePointer)

// feof()
KInt impl_Stdio_Feof(KNativePointer handle) {
    StdioHandle* sh = getStdioHandle(handle);
    if (!sh || !sh->file) {
        return 0;
    }
    return feof(sh->file) ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(Stdio_Feof, KInt, KNativePointer)

// ferror()
KInt impl_Stdio_Ferror(KNativePointer handle) {
    StdioHandle* sh = getStdioHandle(handle);
    if (!sh || !sh->file) {
        return 0;
    }
    return ferror(sh->file) ? 1 : 0;
}
KOALA_INTEROP_DIRECT_1(Stdio_Ferror, KInt, KNativePointer)

// clearerr()
void impl_Stdio_Clearerr(KNativePointer handle) {
    StdioHandle* sh = getStdioHandle(handle);
    if (!sh || !sh->file) {
        return;
    }
    clearerr(sh->file);
}
KOALA_INTEROP_DIRECT_V1(Stdio_Clearerr, KNativePointer)

// fflush()
KInt impl_Stdio_Fflush(KNativePointer handle) {
    StdioHandle* sh = getStdioHandle(handle);
    if (!sh || !sh->file) {
        return EOF;
    }
    int result = fflush(sh->file);
    return result == 0 ? 0 : EOF;
}
KOALA_INTEROP_1(Stdio_Fflush, KInt, KNativePointer)

// fileno()
KInt impl_Stdio_Fileno(KNativePointer handle) {
    StdioHandle* sh = getStdioHandle(handle);
    if (!sh || !sh->file) {
        return -1;
    }
    int fd = fileno(sh->file);
    return fd;
}
KOALA_INTEROP_DIRECT_1(Stdio_Fileno, KInt, KNativePointer)