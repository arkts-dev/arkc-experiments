# ArkTS libcurl API Reference

## Overview

The `@arktsx/curl` library provides faithful bindings to the libcurl C API for ArkTS applications. This document describes the available ArkTS API surface generated from the IDL definitions.

**Status**: Beta (core Easy interface functional, HTTP GET tested successfully, callbacks pending)

## Installation

```bash
# Clone the arkui3 repository
git clone https://gitee.com/rri_opensource/arkui3.git
cd arkui3/arktsx/curl

# Install dependencies and build
npm install
npm run compile
```

## Module Structure

```arkts
import { Curl, CurlEasy, CurlMulti, CurlShare, CurlCode, CurlOption, CurlInfo } from '@arktsx/curl'
```

- **Curl**: Global initialization, cleanup, version, and error utilities
- **CurlEasy**: Single transfer interface (HTTP GET/POST, FTP, etc.)
- **CurlMulti**: Multi handle interface (parallel transfers) - placeholder
- **CurlShare**: Share interface (connection sharing) - placeholder
- **CurlCode**: Error code enumeration
- **CurlOption**: Option constants for `setopt()`
- **CurlInfo**: Information constants for `getinfo()`

## Global Functions (Curl Class)

### `Curl.global_init(flags: int32): int32`
Initialize libcurl globally. Must be called before using any other curl functions.

```arkts
const result = Curl.global_init(0)
if (result !== CurlCode.CURLE_OK) {
  console.error("Initialization failed:", Curl.strerror(result))
}
```

### `Curl.global_cleanup(): void`
Clean up libcurl global state. Call after all curl operations are complete.

### `Curl.version(): String`
Returns libcurl version string.

### `Curl.strerror(code: int32): String`
Returns error string for a curl error code.

## Easy Interface (CurlEasy Class)

The `CurlEasy` class represents a single transfer handle (CURL* in libcurl). It extends `Finalizable` for automatic cleanup.

### Handle Management

#### `static CurlEasy.init(): CurlEasy`
Create a new easy handle.

```arkts
const easy = CurlEasy.init()
```

#### `cleanup(): void`
Explicitly clean up the handle. Called automatically by finalizer if not called manually.

#### `reset(): void`
Reset all options on the handle to default values.

### Option Setting

#### `setopt(option: int32, value: int64 | String | int32): int32`
Set an option on the easy handle. Overloaded for different value types.

```arkts
// Set URL (string)
const result = easy.setopt(CurlOption.URL, "https://example.com")

// Set timeout (integer)
easy.setopt(CurlOption.TIMEOUT, 30)

// Set callback (placeholder - not yet implemented)
// easy.setopt(CurlOption.WRITEFUNCTION, callbackHandle)
```

**Supported option types**:
- `int64`: Integer options (timeouts, flags)
- `String`: String options (URLs, headers, cookies)
- `int32`: Callback handles (future implementation)

### Transfer Execution

#### `perform(): int32`
Perform the transfer synchronously.

```arkts
const result = easy.perform()
if (result === CurlCode.CURLE_OK) {
  console.log("Transfer succeeded")
} else {
  console.error("Transfer failed:", Curl.strerror(result))
}
```

### Information Retrieval

#### `getinfo(info: int32): String`
Get string information from the handle after a transfer.

```arkts
const effectiveUrl = easy.getinfo(CurlInfo.EFFECTIVE_URL)
console.log("Fetched URL:", effectiveUrl)
```

**Note**: Only string info is currently supported. Numeric and pointer info variants pending.

#### `get_received_data(): String`
Get accumulated response data from the write callback.

```arkts
const htmlData = easy.get_received_data()
console.log("Downloaded HTML length:", htmlData.length)
```

**Note**: This method returns data accumulated by the default write callback. If a custom write callback is set, this may not contain complete data.

## Error Codes (CurlCode Enum)

```arkts
export enum CurlCode {
  CURLE_OK = 0,
  CURLE_UNSUPPORTED_PROTOCOL = 1,
  CURLE_FAILED_INIT = 2,
  CURLE_URL_MALFORMAT = 3,
  CURLE_COULDNT_RESOLVE_PROXY = 4,
  CURLE_COULDNT_RESOLVE_HOST = 5,
  CURLE_COULDNT_CONNECT = 6,
  CURLE_HTTP_RETURNED_ERROR = 7,
  CURLE_WRITE_ERROR = 8,
  CURLE_READ_ERROR = 9,
  CURLE_OPERATION_TIMEDOUT = 10,
  CURLE_HTTP_POST_ERROR = 11,
  CURLE_SSL_CONNECT_ERROR = 12,
  CURLE_FUNCTION_NOT_FOUND = 13
}
```

## Constants

### CurlOption Namespace

```arkts
export namespace CurlOption {
  export const URL = 10002           // CURLOPT_URL
  export const WRITEFUNCTION = 20011 // CURLOPT_WRITEFUNCTION
}
```

### CurlInfo Namespace

```arkts
export namespace CurlInfo {
  export const EFFECTIVE_URL = 1048577 // CURLINFO_EFFECTIVE_URL
}
```

**Note**: More constants will be added as implementation progresses.

## Multi Interface (CurlMulti Class)

*Placeholder - implementation pending*

The `CurlMulti` class will manage multiple easy handles for parallel transfers.

```arkts
const multi = CurlMulti.init()
// Future methods: add_handle, remove_handle, perform, poll, etc.
```

## Share Interface (CurlShare Class)

*Placeholder - implementation pending*

The `CurlShare` class will share connections and data between easy handles.

```arkts
const share = CurlShare.init()
// Future methods: setopt
```

## Complete Example

```arkts

export function main(): void {

  console.log("libcurl version:", Curl.version())

  // Initialize libcurl globally
  const initResult = Curl.global_init(0)
  if (initResult !== CurlCode.CURLE_OK) {
    console.error("curl_global_init() failed:", Curl.strerror(initResult))
    return
  }

  // Create easy handle
  const easy = CurlEasy.init()
  console.log("Easy handle created")

  // Set URL
  const url = "https://example.com"
  const setUrlResult = easy.setopt_string(CurlOption.URL, url)
  if (setUrlResult !== CurlCode.CURLE_OK) {
    console.error("Failed to set URL:", Curl.strerror(setUrlResult))
    easy.cleanup()
    Curl.global_cleanup()
    return
  }

  // Perform transfer (uses write callback that accumulates data)
  console.log("Performing HTTP GET to", url)
  const performResult = easy.perform()
  if (performResult !== CurlCode.CURLE_OK) {
    console.error("curl_easy_perform() failed:", Curl.strerror(performResult))
  } else {
    console.log("Transfer succeeded")
    // Get effective URL
    const effectiveUrl = easy.getinfo_string(CurlInfo.EFFECTIVE_URL)
    console.log("Effective URL:", effectiveUrl)

    // Get downloaded HTML data
    const htmlData = easy.get_received_data()
    console.log("Downloaded HTML length:", htmlData.length)
    // Print first 200 characters as a sample
    const sampleLength = Math.min(200, htmlData.length)
    if (sampleLength > 0) {
        console.log("HTML sample:", htmlData.substring(0, sampleLength))
    }
  }

  // Cleanup
  easy.cleanup()
  Curl.global_cleanup()
  console.log("Cleanup done")
}
```

### Advanced Example: Using Callbacks

For more control over data handling, you can implement write callbacks:

```arkts
// Example write callback that collects data in a string
let responseData = ""

// Note: Callback support is currently pending implementation
// This example shows the intended API pattern
const writeCallback = (data: pointer, size: i32, nmemb: i32, userdata: pointer): i32 => {
  // Convert data to string and append
  const chunk = data.toString()  // Simplified - actual implementation uses buffer operations
  responseData += chunk
  return size * nmemb
}

// Set callback option (when implemented)
// easy.setopt(CurlOption.WRITEFUNCTION, writeCallback)
```

## Memory Management

All curl handles (`CurlEasy`, `CurlMulti`, `CurlShare`) extend `Finalizable`, which provides:

1. **Automatic cleanup**: Handles are automatically cleaned up when they go out of scope
2. **Manual control**: Explicit `cleanup()` method for precise timing
3. **Finalizer safety**: Prevents memory leaks if manual cleanup is forgotten

**Best Practice**: Call `cleanup()` explicitly when you're done with a handle, especially in loops or long-running applications.

## Error Handling

Always check return codes from curl functions:

```arkts
const result = easy.perform()
if (result !== CurlCode.CURLE_OK) {
  // Get human-readable error message
  const errorMsg = Curl.strerror(result)
  console.error(`Curl error ${result}: ${errorMsg}`)

  // Handle specific errors
  if (result === CurlCode.CURLE_COULDNT_CONNECT) {
    // Network connectivity issue
  } else if (result === CurlCode.CURLE_OPERATION_TIMEDOUT) {
    // Timeout handling
  }
}
```

## Limitations and Known Issues

1. **Callback support not implemented**: Write, read, progress, debug, and header callbacks are placeholders
2. **Partial function coverage**: Only core Easy interface functions are available
3. **Limited constants**: Only a few option and info constants are defined
4. **Multi/Share interfaces**: Placeholder classes only
5. **TypeScript definitions**: May not fully match generated bindings

## Next Steps

1. Implement callback bridging between C and ArkTS
2. Add remaining libcurl options and info constants
3. Implement `send()`, `recv()`, `pause()`, `duphandle()` methods
4. Complete Multi interface for parallel transfers
5. Add comprehensive test suite

## See Also

- [README.md](./README.md) - General project overview and quick start
- [IMPLEMENTATION.md](./IMPLEMENTATION.md) - Detailed implementation plan and architecture
- [libcurl C API documentation](https://curl.se/libcurl/c/) - Reference for underlying C API

---

*Last updated: 2026-01-27*
*Based on generated bindings from IDL definitions*
*Library version: 0.0.1+devel*