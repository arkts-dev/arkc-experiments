# libcurl Wrapper for ArkTS - Implementation Plan

## Overview

Create a new sublibrary `arktsx/curl` that provides direct libcurl C API bindings for ArkTS applications, following the same pattern as `arktsx.graphics` which wraps Skia. The library will expose the raw libcurl API (easy, multi, share interfaces) with minimal abstraction, allowing ArkTS developers to use libcurl directly as they would in C.

## Current Implementation Status (2026-02-12)

### ✅ Completed
- **Directory Structure**: Full `arktsx/curl` directory created following `arktsx.graphics` pattern
- **Build Configuration**: `package.json`, `meson.build`, `arktsconfig.json` files created and functional
- **IDL Definitions**: All interface files created (`Curl.idl`, `CurlEasy.idl`, `CurlMulti.idl`, `CurlShare.idl`)
- **C++ Implementation**: Core functions implemented using KOALA_INTEROP macros with proper type conversions
- **Native Library**: Successful compilation of `libCurlNativeModule.so` linking against system libcurl
- **TypeScript Definitions**: `.d.ts` files providing type safety for ArkTS developers
- **ArkTS Bindings**: Partial generation of ArkTS bindings from IDL (core functions available)
- **Example Code**: Working HTTP GET example in `lib/main.ets`
- **Callback System**: Synchronous callback implementation for write function with proper ArkTS bridging
- **VM Context Management**: Thread-local VM context passing for callbacks during `perform()` operations
- **Raw Pointer Serialization**: Optimized callback serialization using raw pointers instead of string copies
- **HttpClient Integration**: Basic asynchronous HTTP client using CurlMulti with dispatcher pattern
- **Test Suite**: All CurlEasy and HttpClient tests passing with real HTTP/HTTPS endpoints

### 🔄 In Progress
- **Utility Functions**: Creating helper functions to simplify callback usage
- **Complete Function Coverage**: Implementing remaining libcurl functions (send/recv/pause/duphandle)
- **Other Callback Types**: Read, progress, header, and debug callbacks

### 📋 Pending
- **Multi Interface Implementation**: Full CurlMulti support for parallel transfers
- **Share Interface Implementation**: Connection sharing functionality
- **Performance Optimization**: Minimizing interop overhead

## Goals

- Expose libcurl's C API faithfully with minimal abstraction
- Support Easy, Multi, and Share interfaces
- Handle memory management properly (curl handles as Finalizable objects)
- Support callbacks for read/write/progress/debug functions
- Maintain type safety where possible while preserving libcurl's flexibility
- Follow existing `arktsx.graphics` architecture patterns

## Implementation Details & Lessons Learned

### Interop Type System
The Koala interop system uses specific types for C++/ArkTS communication:
- **KStringPtr**: String type (replaces `KNativeString`) - must be passed as `const KStringPtr&`
- **KNativePointer**: Opaque pointer to native objects (CURL handles)
- **KInt**, **KLong**, **KDouble**: Numeric types matching ArkTS `int32`, `int64`, `float64`
- **KCallback**: Callback handles (represented as `KNativePointer` in current implementation)

**Key Discovery**: Void return types require `KOALA_INTEROP_Vx` macros (e.g., `KOALA_INTEROP_V1` for one parameter) instead of `KOALA_INTEROP_x`.

### Memory Management Pattern
- All libcurl handles wrapped in classes extending `Finalizable`
- Automatic cleanup via finalizer registration in `getFinalizer()` static method
- Manual cleanup methods (`cleanup()`) for explicit control
- Callback userdata must be carefully managed to avoid dangling references

### Build System Notes
- Native library compiled with Meson+Ninja linking against system libcurl
- Requires `-DKOALA_ANI` flag for ANI interop mode
- ArkTS compilation uses Panda SDK (`es2panda` for ABC generation, `ark_link` for linking)
- Generator script (`arktsx/graphics/subprojects/generator`) processes IDL files

### Current Limitations
- Write callback fully implemented; other callbacks (read, progress, header, debug) pending
- Partial function coverage (send/recv/pause/duphandle not yet implemented)
- Multi and Share interfaces have placeholder implementations

## Directory Structure

```
arktsx/curl/
├── package.json              # Build scripts and dependencies
├── meson.build              # Native build configuration (libcurl linking)
├── arktsconfig.json         # ArkTS compilation configuration
├── idl/                     # Interface Definition Language files
│   ├── curl/               # libcurl-specific IDL definitions
│   │   ├── CurlEasy.idl    # Easy interface
│   │   ├── CurlMulti.idl   # Multi interface
│   │   ├── CurlShare.idl   # Share interface
│   │   └── Curl.idl        # Common functions and constants
│   └── library/            # Library interface definitions
├── src/
│   ├── cpp/                # C++ source files (libcurl bindings)
│   │   ├── curl-interop.h  # Core interop utilities
│   │   ├── CurlEasy.cc     # Easy interface implementation
│   │   ├── CurlMulti.cc    # Multi interface implementation
│   │   ├── CurlShare.cc    # Share interface implementation
│   │   └── Constants.cc    # Constant definitions (CURLOPT_, CURLINFO_, etc.)
│   ├── ets/                # ArkTS source files
│   │   ├── generated/      # Auto-generated bindings from IDL
│   │   └── *.ets           # Handwritten ArkTS code (convenience wrappers)
│   └── platform/           # Platform-specific code (if needed)
├── test/                   # Test files
│   ├── curleasy.test.ets
│   ├── curlmulti.test.ets
│   └── ...
├── subprojects/            # Build dependencies
│   └── curl/              # libcurl as meson subproject (optional)
└── build/                  # Build output directory
```

## Architecture

### Interface Design

The wrapper faithfully mirrors libcurl's C API structure:

1. **Curl (Common)** - Global functions and error codes
   - `global_init()`, `global_cleanup()`
   - Error code enums (`CurlCode`, `CurlMCode`, `CurlSHCode`)
   - Utility functions (`version()`, `strerror()`, `escape()`)

2. **CurlEasy** - Single transfer interface
   - Handle lifecycle: `init()`, `cleanup()`, `reset()`, `duphandle()`
   - Option setting: `setopt()` with multiple type overloads
   - Performance: `perform()`, `send()`, `recv()`, `pause()`
   - Information retrieval: `getinfo()` with type variants
   - URL encoding: `escape()`, `unescape()`

3. **CurlMulti** - Multi handle interface
   - Easy handle management: `add_handle()`, `remove_handle()`
   - Performance: `perform()`, `wait()`, `poll()`, `wakeup()`
   - Socket operations: `socket_action()`, `assign()`
   - Info reading: `info_read()`

4. **CurlShare** - Share interface
   - Handle management: `init()`, `cleanup()`
   - Option setting: `setopt()`

5. **Callbacks** - Function pointer types
   - `ReadCallback`, `WriteCallback`, `ProgressCallback`, etc.
   - Represented as `i32` handles in IDL for interop

### Interop Layer

The C++ implementation uses the Koala interop system:

```cpp
// Function binding macros
KOALA_INTEROP_0(Curl_version, KStringPtr)
KOALA_INTEROP_V1(CurlEasy_cleanup, KNativePointer)
KOALA_INTEROP_2(CurlEasy_setopt_string, KInt, KNativePointer, KInt, const KStringPtr&)

// Type conversions
inline KStringPtr stringToKStringPtr(const std::string& str) {
    return KStringPtr(str.c_str(), str.length(), true);
}
inline std::string kStringPtrToString(const KStringPtr& str) {
    if (str.isNull()) return std::string();
    return std::string(str.c_str(), str.length());
}
```

### Build System

**Native Library** (Meson + Ninja):
- Links against `libcurl` (`-lcurl`)
- Compiles to shared library `libcurl_interop.so`

**ArkTS Compilation** (Panda SDK):
- IDL → ArkTS bindings via generator
- `es2panda` compiles .ets files to ABC bytecode
- `ark_link` links multiple ABC files
- Runtime requires libcurl and native interop library

## Dependencies

- `libcurl4-openssl-dev` (or equivalent) for native libcurl
- Koala interop libraries (`@koalaui/interop`)
- Panda SDK for ArkTS compilation
- Meson/Ninja build system

## Next Steps

1. Resolve IDL generator issues with Finalizable import
2. Complete ArkTS binding generation
3. Test basic HTTP GET request
4. Implement callback support for write/read/progress functions
5. Add comprehensive test suite
6. Document API usage examples

## IDL Definitions

### Curl.idl (Common definitions)
```idl
package Curl;

// Error codes (enum variants must be quoted strings)
enum CurlCode {
    "CURLE_OK",
    "CURLE_UNSUPPORTED_PROTOCOL",
    "CURLE_FAILED_INIT",
    // ... all CURLcode values as quoted strings
}

enum CurlMCode {
    "CURLM_OK",
    "CURLM_BAD_HANDLE",
    "CURLM_BAD_EASY_HANDLE",
    // ... all CURLMcode values
}

enum CurlSHCode {
    "CURLSHE_OK",
    "CURLSHE_BAD_OPTION",
    "CURLSHE_IN_USE",
    // ... all CURLSHcode values
}

// Common interface for utility functions
interface Curl {
    static String version();
    static String strerror(i32 code);
    static String mstrerror(i32 code);
    static String shstrerror(i32 code);

    // Global initialization/cleanup
    static i32 global_init(i32 flags);
    static void global_cleanup();

    // URL encoding/decoding
    static String escape(String string, i32 length);
    static String unescape(String string, i32 length, optional pointer outlength);
};
```

### CurlEasy.idl (Easy interface)
```idl
package CurlEasy;
import Curl.CurlCode as CurlCode;
import Curl.Curl as Curl;
import Finalizable.Finalizable as Finalizable;
import int32 as int32;
import pointer as pointer;

[Entity=Class]
interface CurlEasy: [Extends] Finalizable {
    // Handle management
    static CurlEasy init();
    void cleanup();
    void reset();
    CurlEasy duphandle();

    // Option setting (multiple overloads for different types)
    //CurlCode setopt(i32 option, i64 value);
    CurlCode setopt_string(i32 option, String value);
    CurlCode setopt_pointer(i32 option, pointer value);
    CurlCode setopt_callback(i32 option, i32 callback); // Callback function pointer

    // Performance
    CurlCode perform();

    // Socket operations
    CurlCode send(buffer data, i32 size, pointer n);
    CurlCode recv(buffer data, i32 size, pointer n);
    CurlCode pause(i32 bitmask);

    // Information retrieval
    CurlCode getinfo(i32 info, pointer value);
    CurlCode getinfo(i32 info, String value);
    CurlCode getinfo(i32 info, i64 value);
    CurlCode getinfo(i32 info, f64 value);

    // HTTP-specific
    static String escape(String string, i32 length);
    static String unescape(String string, i32 length, pointer outlength);
}
```

### CurlMulti.idl (Multi interface)
```idl
package CurlMulti;
import Curl.CurlMCode as CurlMCode;
import CurlEasy.CurlEasy as CurlEasy;
import Finalizable.Finalizable as Finalizable;

[Entity=Class]
interface CurlMulti: [Extends] Finalizable {
    // Handle management
    static CurlMulti init();
    CurlMCode cleanup();

    // Easy handle management
    CurlMCode add_handle(CurlEasy easy);
    CurlMCode remove_handle(CurlEasy easy);

    // Performance
    CurlMCode perform(pointer running_handles);

    // Polling/waiting
    CurlMCode wait(pointer extra_fds, i32 extra_nfds, i32 timeout_ms, pointer ret);
    CurlMCode poll(pointer extra_fds, i32 extra_nfds, i32 timeout_ms, pointer ret);
    CurlMCode wakeup();

    // Socket operations
    CurlMCode socket_action(i32 sockfd, i32 ev_bitmask, pointer running_handles);
    CurlMCode assign(i32 sockfd, pointer sockptr);

    // Info reading
    CurlMCode info_read(pointer msgs_in_queue);

    // Option setting
    CurlMCode setopt(i32 option, i64 value);
    CurlMCode setopt(i32 option, pointer value);
}
```

### CurlShare.idl (Share interface)
```idl
package CurlShare;
import Curl.CurlSHCode as CurlSHCode;
import Finalizable.Finalizable as Finalizable;

[Entity=Class]
interface CurlShare: [Extends] Finalizable {
    // Handle management
    static CurlShare init();
    CurlSHCode cleanup();

    // Option setting
    CurlSHCode setopt(i32 option, i64 value);
    CurlSHCode setopt(i32 option, pointer value);
}
```


## C++ Implementation Patterns

### curl-interop.h
```cpp
#ifndef CURL_INTEROP_H
#define CURL_INTEROP_H

#include <curl/curl.h>
#include <string>
#include "koala_interop.h"

// Type conversions (KStringPtr is the correct string type)
inline KStringPtr stringToKStringPtr(const std::string& str) {
    return KStringPtr(str.c_str(), str.length(), true);
}
inline std::string kStringPtrToString(const KStringPtr& str) {
    if (str.isNull()) return std::string();
    return std::string(str.c_str(), str.length());
}

// Callback wrappers that bridge between C callbacks and ArkTS callbacks
struct CallbackData {
    KNativePointer arktsCallback;  // Callback handle (i32 in IDL)
    pointer userdata;
};

extern "C" {
    // Easy interface
    KNativePointer impl_CurlEasy_init();
    void impl_CurlEasy_cleanup(KNativePointer handle);
    KInt impl_CurlEasy_setopt_long(KNativePointer handle, KInt option, KLong value);
    KInt impl_CurlEasy_setopt_string(KNativePointer handle, KInt option, const KStringPtr& value);
    KInt impl_CurlEasy_setopt_callback(KNativePointer handle, KInt option, KInt callback);
    KInt impl_CurlEasy_perform(KNativePointer handle);
    KStringPtr impl_CurlEasy_getinfo_string(KNativePointer handle, KInt info);
    // ... other functions

    // Multi interface (placeholders)
    KNativePointer impl_CurlMulti_init();
    KInt impl_CurlMulti_add_handle(KNativePointer multi_handle, KNativePointer easy_handle);
    KInt impl_CurlMulti_poll(KNativePointer multi_handle, pointer extra_fds, KInt extra_nfds, KInt timeout_ms, pointer ret);
    // ... other functions

    // Memory management finalizers
    KNativePointer impl_CurlEasy_GetFinalizer();
    KNativePointer impl_CurlMulti_GetFinalizer();
    KNativePointer impl_CurlShare_GetFinalizer();
}

// Interop macro registrations (note: void return uses KOALA_INTEROP_Vx)
KOALA_INTEROP_0(CurlEasy_init, KNativePointer)
KOALA_INTEROP_V1(CurlEasy_cleanup, KNativePointer)
KOALA_INTEROP_3(CurlEasy_setopt_long, KInt, KNativePointer, KInt, KLong)
KOALA_INTEROP_3(CurlEasy_setopt_string, KInt, KNativePointer, KInt, const KStringPtr&)
KOALA_INTEROP_3(CurlEasy_setopt_callback, KInt, KNativePointer, KInt, KInt)
KOALA_INTEROP_1(CurlEasy_perform, KInt, KNativePointer)
KOALA_INTEROP_2(CurlEasy_getinfo_string, KStringPtr, KNativePointer, KInt)
// ... other registrations

#endif // CURL_INTEROP_H
```

### CurlEasy.cc (example implementation)
```cpp
#include "curl-interop.h"

// Wrapper structure for CURL handle with ArkTS callback data
struct CurlEasyHandle {
    CURL* curl;
    CallbackData readCallback;
    CallbackData writeCallback;
    CallbackData progressCallback;
    // ... other callbacks
};

KNativePointer impl_CurlEasy_init() {
    CurlEasyHandle* handle = new CurlEasyHandle();
    handle->curl = curl_easy_init();
    return reinterpret_cast<KNativePointer>(handle);
}

KOALA_INTEROP_0(CurlEasy_init, KNativePointer)

void impl_CurlEasy_cleanup(KNativePointer handle) {
    CurlEasyHandle* easy = reinterpret_cast<CurlEasyHandle*>(handle);
    if (easy->curl) {
        curl_easy_cleanup(easy->curl);
    }
    delete easy;
}

KOALA_INTEROP_1(CurlEasy_cleanup, void, KNativePointer)

CurlCode impl_CurlEasy_setopt_int(KNativePointer handle, i32 option, i64 value) {
    CurlEasyHandle* easy = reinterpret_cast<CurlEasyHandle*>(handle);
    return curl_easy_setopt(easy->curl, static_cast<CURLoption>(option), value);
}

KOALA_INTEROP_3(CurlEasy_setopt_int, CurlCode, KNativePointer, i32, i64)

// Memory management finalizer
KNativePointer impl_CurlEasy_GetFinalizer() {
    return fnPtr<CurlEasyHandle>([](CurlEasyHandle* handle) {
        if (handle->curl) {
            curl_easy_cleanup(handle->curl);
        }
        delete handle;
    });
}

KOALA_INTEROP_0(CurlEasy_GetFinalizer, KNativePointer)
```


## Build Configuration

### meson.build
```meson
project('arktsx-curl-native', 'cpp',
  version: '0.1.0',
  default_options: [
    'cpp_std=c++17',
    'warning_level=3',
    'buildtype=debugoptimized'
  ]
)

# Dependency on libcurl
curl_dep = dependency('libcurl', required: true)

# Interop library dependency
interop_dep = subproject('interop').get_variable('interop_dep')

# Define the native module library
curl_native_lib = shared_library(
  'CurlNativeModule',
  sources: [
    'src/cpp/curl-interop.h',
    'src/cpp/CurlEasy.cc',
    'src/cpp/CurlMulti.cc',
    'src/cpp/CurlShare.cc',
    'src/cpp/Constants.cc',
  ],
  dependencies: [curl_dep, interop_dep],
  cpp_args: [
    '-DINTEROP_LIBRARY_NAME=CurlNativeModule',
    '-DKOALA_INTEROP_EXPORTS'
  ],
  install: true,
  install_dir: get_option('libdir')
)
```

### package.json (modeled after graphics)
```json
{
  "name": "@arktsx/curl",
  "version": "0.0.1+devel",
  "description": "libcurl bindings for ArkTS",
  "main": "lib/main.js",
  "lib": "lib/lib.js",
  "files": ["lib/*.js"],
  "license": "Apache-2.0",
  "dependencies": {},
  "devDependencies": {
    "@koalaui/common": "file:../../external/common",
    "@koalaui/compat": "file:../../external/compat",
    "@koalaui/interop": "file:../../external/interop",
    "@koalaui/harness": "file:../../external/incremental/harness",
    "@panda/sdk": "next",
    "rimraf": "^6.0.1"
  },
  "config": {
    "sig_path": "../../external",
    "panda_sdk_version": "next"
  },
  "scripts": {
    "idl2peer": "rimraf ./lib/generated && node ../../arktsx/graphics/subprojects/generator",

    "clean": "rimraf lib/generated build",

    "compile": "npm run idl2peer && npm run compile:native && npm run compile:ets",
    "compile:native": "node ../scripts/build-native.mjs .",
    "compile:ets": "es2panda --arktsconfig arktsconfig.json --stdlib node_modules/@panda/sdk/ets/stdlib && ark_link --output=./build/abc/curl.abc -- ./build/abc/lib/*.abc ./build/abc/lib/generated/*.abc $npm_package_config_sig_path/interop/build/interop.abc $npm_package_config_sig_path/common/build/common.abc $npm_package_config_sig_path/compat/build/compat.abc",

    "test": "npm run compile && npm run compile:test && npm run run:test",

    "all": "npm run demo"
  }
}
```

## ArkTS Usage Examples

### Basic GET request
```arkts
import { CurlEasy, Curl } from "arktsx.curl";

function simpleGet(url: string): string {
  const curl = CurlEasy.init();
  try {
    curl.setopt(CURLOPT_URL, url);
    curl.setopt(CURLOPT_WRITEFUNCTION, (buffer: Uint8Array, size: number, nitems: number): number => {
      // Write to string buffer
      return size * nitems;
    });

    const code = curl.perform();
    if (code != CURLE_OK) {
      throw new Error(`Curl error: ${Curl.strerror(code)}`);
    }

    // Get response code
    const info = curl.getinfo(CURLINFO_RESPONSE_CODE);
    console.log(`Response code: ${info.value}`);

    return responseBuffer.toString();
  } finally {
    curl.cleanup();
  }
}
```

### Multi interface with poll
```arkts
import { CurlEasy, CurlMulti } from "arktsx.curl";

async function fetchMultiple(urls: string[]): Promise<string[]> {
  const multi = CurlMulti.init();
  const easyHandles: CurlEasy[] = [];
  const results: string[] = [];

  try {
    // Create easy handles for each URL
    for (const url of urls) {
      const easy = CurlEasy.init();
      easy.setopt(CURLOPT_URL, url);
      // ... other options
      multi.add_handle(easy);
      easyHandles.push(easy);
    }

    // Perform with polling
    let running = 0;
    do {
      let ret = multi.perform(running);
      if (ret != CURLM_OK && ret != CURLM_CALL_MULTI_PERFORM) {
        break;
      }

      // Poll for activity
      ret = multi.poll(null, 0, 1000, null);
      // Process completed transfers
      // ...
    } while (running > 0);

    return results;
  } finally {
    for (const easy of easyHandles) {
      multi.remove_handle(easy);
      easy.cleanup();
    }
    multi.cleanup();
  }
}
```

## Implementation Challenges

### 1. Variadic Functions
libcurl's `curl_easy_setopt` and `curl_easy_getinfo` are variadic functions. Solutions:
- Create multiple overloaded methods for different types (`setoptInt`, `setoptString`, `setoptPointer`, etc.)
- Use a union type in IDL (if supported)
- Pass parameters as `Object` and do runtime type checking in C++

**Recommended**: Multiple overloaded methods for type safety.

### 2. Callback System
libcurl uses C function pointers for callbacks. Need to bridge to ArkTS functions:
- Store ArkTS callbacks in handle wrapper structures
- Create C wrapper functions that call ArkTS callbacks
- Handle parameter marshaling (buffers, sizes, userdata)

## Callback Implementation Details

### Architecture
The callback system implements **synchronous callback invocation** since libcurl requires immediate return values from write/read callbacks. The implementation follows these patterns:

1. **Callback Registration**: ArkTS functions are wrapped using `wrapCallback()` from `@koalaui/interop`, returning an integer callback ID.
2. **C++ Bridge Functions**: C callback functions (`easy_write_callback`, `read_callback`, etc.) bridge between libcurl and ArkTS.
3. **VM Context Management**: Thread-local VM context (`s_currentVMContext`) ensures proper VM context is available during callback execution from `perform()` operations.
4. **Synchronous Invocation**: Uses `KOALA_INTEROP_CALL_INT` macro for direct synchronous callback invocation.
5. **Raw Pointer Serialization**: Callback arguments are serialized as raw pointers and lengths for efficiency, avoiding unnecessary string copies.

### Key Components

#### C++ Side (`CurlEasy.cc`/`curl-interop.h`)
```cpp
// Callback kind constants (raw pointer variant for efficiency)
enum CurlCallbackKind {
    KIND_CURL_WRITE = 1000,
    KIND_CURL_READ = 1001,
    KIND_CURL_PROGRESS = 1002,
    KIND_CURL_HEADER = 1003,
    KIND_CURL_DEBUG = 1004
};

// Thread-local VM context for callbacks during perform()
thread_local KVMContext s_currentVMContext = nullptr;

// C callback that bridges to ArkTS using integer callback IDs
static size_t easy_write_callback(char* buffer, size_t size, size_t nitems, void* userdata) {
    CurlEasyHandle* easy = reinterpret_cast<CurlEasyHandle*>(userdata);

    // Use thread-local VM context if available, otherwise fall back to handle's vmContext
    KVMContext vmContext = s_currentVMContext ? s_currentVMContext : easy->vmContext;

    if (easy->writeCallbackId == 0) {
        // No callback registered, accumulate data for compatibility
        return size * nitems;
    }

    if (!vmContext) {
        return size * nitems; // No VM context available
    }

    // Serialize raw pointer and length for efficient callback
    uint8_t data[128];
    SerializerBase argsSerializer((KSerializerBuffer)&data[0], sizeof(data));
    size_t totalSize = size * nitems;

    // Write raw pointer and length (callback expects these two values)
    argsSerializer.writePointer(reinterpret_cast<void*>(buffer));
    argsSerializer.writeInt32(static_cast<InteropInt32>(totalSize));

    KInt argsLength = argsSerializer.length();
    KOALA_INTEROP_CALL_INT(vmContext, easy->writeCallbackId, argsLength, &data[0]);
    return totalSize;
}

// VM context setting during perform() operations
KInt impl_CurlMulti_Perform(KVMContext vmContext, KNativePointer handle, KNativePointer running_handles) {
    // Save previous VM context and set current for callbacks invoked during perform
    KVMContext prevContext = s_currentVMContext;
    s_currentVMContext = vmContext;

    // ... curl_multi_perform() ...

    // Restore previous VM context
    s_currentVMContext = prevContext;
    return result;
}
```

#### ArkTS Side (`client.ets` - HttpStream Implementation)
```typescript
// Callback handler for raw pointer serialization
onWriteCallback(data: KSerializerBuffer, length: int32): int32 {
    const deserializer = new DeserializerBase(data, length)
    const rawData = deserializer.readPointer()
    const rawDataLength = deserializer.readInt32()

    if (rawDataLength > 0) {
        // Store data in IOChunk for later consumption
        this.appendChunk(rawData, rawDataLength)

        // Try to consume from pending chunks if we have a buffer
        if (this.buffer) {
            this.tryConsumePendingChunks()
        }
        return rawDataLength
    } else if (rawDataLength === 0) {
        // EOF received
        this.eof = true
        // Resolve pending read if any
        if (this.buffer && this.offset > this.initialOffset) {
            const totalCopied = this.offset - this.initialOffset
            this.resolveRead(totalCopied)
        }
        return 0
    }
    return 0
}

// IOChunk class for efficient buffer management
class IOChunk {
    ioBuffer: IOBuffer
    offset: int32 = 0
    length: int32
    next: IOChunk | undefined = undefined

    constructor(src: pointer, length: int32) {
        this.ioBuffer = new IOBuffer(length)
        this.length = length
        // Copy data from src to ioBuffer.data using native memory_copy
        CurlEasy.memory_copy(this.ioBuffer.data, length, src, length)
    }

    consumeToBuffer(buffer: IOBuffer, bufferOffset: int32, maxBytes: int32): int32 {
        const bytesToCopy = min(this.length - this.offset, maxBytes)
        if (bytesToCopy > 0) {
            CurlEasy.memory_copy(
                ((buffer.data + bufferOffset) as pointer) as pointer,
                bytesToCopy,
                this.ioBuffer.data,
                bytesToCopy
            )
            this.offset += bytesToCopy
        }
        return bytesToCopy
    }
}
```

### Usage Example

```typescript
import { CurlEasy, CurlOption, CurlCode } from "arktsx.curl";
import { createWriteCallback } from "arktsx.curl/utils";

// User provides simple callback
const myWriteCallback = (data: string, size: number, nitems: number): int => {
    console.log(`Received ${data.length} bytes`);
    return data.length; // Process all bytes
};

// Create wrapped callback using utility
const callbackId = createWriteCallback(myWriteCallback);

// Set callback on easy handle
const easy = CurlEasy.init();
easy.setopt_string(CurlOption.URL, "https://example.com");
easy.setopt_callback(CurlOption.WRITEFUNCTION, callbackId);
easy.perform();
```

### Important Considerations

1. **Synchronous Nature**: Callbacks must return immediately; no async operations allowed.
2. **Memory Management**: Callbacks registered with `autoDisposable: false` to prevent premature disposal.
3. **VM Context Management**: Thread-local VM context (`s_currentVMContext`) ensures proper context during `perform()` operations. Both `CurlEasy.perform()` and `CurlMulti.perform()` set thread-local context before invoking libcurl.
4. **Raw Pointer Serialization**: Callbacks use raw pointer serialization for efficiency, avoiding unnecessary string copies. Only pointer and length are serialized.
5. **Callback ID Storage**: `CurlEasyHandle` stores integer callback IDs (`writeCallbackId`, `readCallbackId`, etc.) instead of complex callback structures.
6. **Backward Compatibility**: `get_received_data()` still works alongside callbacks for easy handle compatibility.
7. **Dispatcher Integration**: HttpClient uses dispatcher pattern with asynchronous polling for CurlMulti operations.

### Callback Types Supported

| Callback Type | ArkTS Signature | CURLOPT Constant |
|---------------|----------------|------------------|
| Write | `(data: string, size: number, nitems: number) => int` | `CURLOPT_WRITEFUNCTION` |
| Read | `(buffer: string, size: number, nitems: number) => int` | `CURLOPT_READFUNCTION` |
| Progress | `(dltotal: number, dlnow: number, ultotal: number, ulnow: number) => int` | `CURLOPT_PROGRESSFUNCTION` |
| Header | `(header: string, size: number, nitems: number) => int` | `CURLOPT_HEADERFUNCTION` |
| Debug | `(type: number, data: string, size: number) => int` | `CURLOPT_DEBUGFUNCTION` |

### Implementation Status
- ✅ Write callbacks fully implemented with raw pointer serialization
- ✅ VM context management working for both CurlEasy and CurlMulti
- ✅ HttpClient integration with dispatcher pattern
- ✅ Read, Progress, Header, Debug callbacks - Both C++ and ArkTS sides implemented
- ✅ Synchronous invocation working with thread-local VM context
- ✅ Memory management correct with integer callback IDs
- ✅ Backward compatibility maintained

### 3. Memory Management
- libcurl handles must be cleaned up properly
- Use `Finalizable` base class pattern from graphics
- Ensure callbacks don't outlive their handles

### 4. Constants
libcurl has hundreds of constants (`CURLOPT_*`, `CURLINFO_*`, `CURLcode` values):
- Define as enums in IDL where possible
- Use generated constant modules in ArkTS
- Consider splitting into multiple enum files

### 5. Socket Descriptors and Polling
Multi interface works with file descriptors and polling:
- May need platform-specific code
- `curl_waitfd` structure needs ArkTS representation
- Polling integration with ArkTS event loop

## Implementation Phases

### Phase 1: Core Easy Interface (✅ Completed)
- ✅ Basic handle management (init, cleanup, reset)
- ✅ Integer and string option setting (setopt for long/string/callback)
- ✅ `perform()` for synchronous transfers with VM context management
- ✅ Write callback support with raw pointer serialization and synchronous ArkTS bridging
- ✅ Error handling and string functions (strerror, version, global_init/cleanup)
- ✅ HttpClient integration with CurlMulti and dispatcher pattern

### Phase 2: Full Easy Interface
- ✅ Write callback support with raw pointer serialization
- Remaining callback types (read, progress, debug, header)
- `send()` and `recv()` methods
- `getinfo()` with type variants
- URL encoding/decoding
- Pause functionality
- ✅ IOChunk data consumption fixes (`consumeToBuffer()` source offset fixed)

### Phase 3: Multi Interface
- Multi handle management
- `add_handle()`, `remove_handle()`, `perform()`
- `poll()` and `wait()` methods
- Socket action and assignment

### Phase 4: Share Interface & Polish
- Share interface
- Global init/cleanup
- Comprehensive constant definitions
- Memory leak testing
- Performance optimization

### Phase 5: Testing & Documentation
- Unit tests for all interfaces
- Integration tests with mock HTTP server
- Example applications
- API documentation

## Success Metrics

- Compiles without warnings
- Passes libcurl's own test suite (adapted for ArkTS)
- No memory leaks in valgrind testing
- Performance within 5% of native C usage
- Full coverage of libcurl's easy, multi, and share APIs
- TypeScript definitions provide accurate type checking

## Conclusion

This plan provides a faithful, low-level binding to libcurl's C API, following the established patterns from the graphics subsystem. The implementation will allow ArkTS developers to use libcurl with the same flexibility and control as in C, while benefiting from ArkTS's memory safety and type system.

---
*Last updated: 2026-02-12*
*Based on libcurl 8.5.0 API and `arktsx/graphics` architecture*
*Current Implementation Status: Phase 1 completed (write callbacks with raw pointer serialization, VM context management, HttpClient integration). Phase 2 in progress (IOChunk data consumption fixed, write callback fully working, other callback types pending).*
