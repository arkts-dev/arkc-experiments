# ArkTS libcurl Wrapper

## Overview

The ArkTS libcurl wrapper (`@arktsx/curl`) provides comprehensive HTTP and network protocol support for ArkTS applications through faithful bindings to the libcurl C library. Following the established architectural patterns of the Koala ArkTS framework, this wrapper exposes libcurl's complete C API surface to ArkTS with minimal abstraction, enabling developers to leverage libcurl's powerful networking capabilities directly from ArkTS code.

This library brings the full power of libcurl—the industry-standard, battle-tested networking library used by curl command-line tool—to the ArkTS ecosystem. It supports HTTP/1.1, HTTP/2, HTTPS, FTP, FTPS, SFTP, SMTP, POP3, IMAP, and dozens of other protocols, with SSL/TLS support via OpenSSL or other backends.

## Key Features

- **Complete Protocol Support**: HTTP/1.1, HTTP/2, HTTPS, FTP, FTPS, SFTP, SMTP, POP3, IMAP, LDAP, SCP, and more
- **SSL/TLS Security**: Built-in support for OpenSSL, GnuTLS, mbedTLS, or Schannel backends
- **High Performance**: Asynchronous I/O, connection pooling, and multiplexing support
- **Faithful API**: Direct 1:1 mapping to libcurl C API—no abstraction layers hiding functionality
- **Memory Safe**: Automatic handle cleanup via Finalizable base class with manual control options
- **Type Safe**: Full TypeScript definitions with enum constants and proper callback signatures
- **Multi-Interface Support**: Easy interface (single transfers), Multi interface (parallel transfers), Share interface (connection sharing)
- **Proxy Support**: HTTP, HTTPS, SOCKS4, SOCKS5 proxies with authentication
- **Authentication Methods**: Basic, Digest, NTLM, Negotiate, Bearer token, OAuth 2.0
- **Compression**: gzip, deflate, brotli support
- **Cookie Handling**: Full cookie jar support with file persistence
- **Internationalization**: UTF-8 URL handling, IDN support

## Design Philosophy

### Faithful C API Mapping
The wrapper maintains a direct 1:1 correspondence with libcurl's C API, ensuring that:
- All libcurl functions, constants, and data structures are available in ArkTS
- Memory management follows libcurl's patterns (explicit cleanup with Finalizable safety nets)
- Error codes and behaviors match native libcurl exactly
- No higher-level abstractions that could limit flexibility or hide libcurl features

### Memory Safety Through Finalizable
All libcurl handles (CURL*, CURLM*, CURLSH*) are wrapped as ArkTS classes extending `Finalizable`, providing:
- Automatic cleanup when handles go out of scope
- Manual cleanup methods for precise control
- Protection against common memory leaks in networking code

### Type Safety with ArkTS
While preserving libcurl's dynamic nature, the wrapper adds type safety through:
- TypeScript definitions for compile-time checking
- Overloaded methods for different parameter types (string, integer, callback)
- Enum definitions for constants (CURLOPT_*, CURLINFO_*, error codes)
- Proper callback typing with ArkTS function signatures


## Quick Start

### Installation

```bash
# Clone the arkui3 repository
git clone https://gitee.com/rri_opensource/arkui3.git
cd arkui3/arktsx/curl

# Install dependencies
npm install

# Build native library and ArkTS bindings
npm run compile

# Run the example HTTP GET request
npm run demo
```

### Basic HTTP GET Request

Here's a simple example that fetches a webpage:

```arkts
import { Curl, CurlEasy, CurlCode, CurlOption, CurlInfo } from '@arktsx/curl'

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
  const setUrlResult = easy.setopt(CurlOption.URL, url)
  if (setUrlResult !== CurlCode.CURLE_OK) {
    console.error("Failed to set URL:", Curl.strerror(setUrlResult))
    easy.cleanup()
    Curl.global_cleanup()
    return
  }

  // Perform transfer (uses default write callback to stdout)
  console.log("Performing HTTP GET to", url)
  const performResult = easy.perform()
  if (performResult !== CurlCode.CURLE_OK) {
    console.error("curl_easy_perform() failed:", Curl.strerror(performResult))
  } else {
    console.log("Transfer succeeded")
    // Get effective URL
    const effectiveUrl = easy.getinfo(CurlInfo.EFFECTIVE_URL)
    console.log("Effective URL:", effectiveUrl)
  }

  // Cleanup
  easy.cleanup()
  Curl.global_cleanup()
  console.log("Cleanup done")
}
```

## Use Cases

### Web API Integration
- Fetch REST API data with full HTTP method support (GET, POST, PUT, DELETE, PATCH)
- Handle JSON/XML payloads with proper Content-Type headers
- Manage authentication tokens, cookies, and sessions
- Implement rate limiting and retry logic with exponential backoff

### File Transfer
- Upload/download files via HTTP/HTTPS with progress tracking
- Resume interrupted transfers with range requests
- FTP/FTPS/SFTP file operations with directory listing
- Large file streaming with memory-efficient buffering

### Network Diagnostics
- HTTP/2 and HTTP/3 protocol testing
- SSL/TLS certificate validation and inspection
- Proxy configuration testing and debugging
- Network latency and throughput measurement

### Email Protocols
- Send emails via SMTP with authentication and attachments
- Retrieve emails via POP3/IMAP with folder management
- Parse MIME messages and handle encoding

### Real-time Communication
- WebSocket connections (via libcurl's HTTP upgrade)
- Server-Sent Events (SSE) streaming
- Long-polling implementations

## Design Principles

1. **Faithfulness** - Direct mapping to libcurl C API, no higher-level abstractions
2. **Completeness** - All major libcurl interfaces (easy, multi, share)
3. **Type Safety** - TypeScript definitions and proper error handling
4. **Memory Safety** - Finalizable base class for automatic cleanup
5. **Interop Efficiency** - Minimal overhead between ArkTS and C

## References

- [libcurl C API documentation](https://curl.se/libcurl/c/)
- [Koala ArkTS framework architecture](../CLAUDE.md)
- [arktsx.graphics pattern](../graphics/)
