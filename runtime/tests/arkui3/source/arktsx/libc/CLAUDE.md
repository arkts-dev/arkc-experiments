# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with the libc module in this repository.

## Project Overview

This is the **libc bindings module** for ArkTS, providing native file system and I/O operations through ArkTS interfaces. The module exposes essential libc functions for file handling, directory operations, and stdio streams to ArkTS applications.

## Directory Structure

- `idl/` - Interface Definition Language (IDL) files
  - `libc/` - Core libc interfaces
    - `Libc.idl` - Utility functions (errno, strerror)
    - `File.idl` - File descriptor operations interface
    - `Stdio.idl` - FILE* stream operations interface
    - `Dir.idl` - Directory operations interface
    - `OpenFlags.idl` - File open flag constants
    - `SeekFlags.idl` - Seek position constants
    - `FileMode.idl` - File permission constants
  - `library/` - Shared interfaces
    - `Finalizable.idl` - Finalizable base interface for resource management

- `src/` - Source code
  - `cpp/` - Native C++ implementations
    - `libc-interop.h` - Common headers and wrapper structures
    - `libc-interop.cc` - Libc utility implementations
    - `Libc.cc` - Error handling implementations
    - `File.cc` - File descriptor operations
    - `Stdio.cc` - Stdio stream operations
    - `Dir.cc` - Directory operations
  - `ets/` - ArkTS source files (generated from IDL)
    - `generated/` - Auto-generated bindings from IDL

- `test/` - Test suite
  - `index.test.ets` - Test runner
  - `File.test.ets` - File operation tests
  - `Stdio.test.ets` - Stdio operation tests
  - `Dir.test.ets` - Directory operation tests
  - `resources/` - Test resources
    - `test.txt` - Sample text file for I/O tests

- `demo/` - Example application
  - `lib/demo.ets` - Demonstration of libc functionality

- `build/` - Build output directory
  - `<target>/` - Meson build directory per native target (e.g. `linux-x64/`)
  - `abc/` - Compiled ArkTS bytecode
  - `abc-test/` - Compiled test bytecode
  - `abc-demo/` - Compiled demo bytecode
- `prebuilts/<target>/` - Installed native shared library (`hook/build.yml` delivers it)

## Build System

The project uses two compilation toolchains:
- **Native bindings**: `meson` and `ninja` for building the C++ shared library
- **ArkTS compilation**: Panda SDK (`es2panda` and `ark_link`) for ArkTS compilation and linking

### Key Configuration Files

- `package.json` - Project metadata with build and test scripts
- `arkts.yml` - Module, dependency and test-target configuration
- `meson.build` - Native build configuration for meson
- `.idlizer.config.json` - IDL generator configuration

### Available Scripts (package.json)

```bash
# Generate ArkTS bindings from IDL definitions
npm run idl2peer

# Clean build directories
npm run clean

# Complete compilation (native + ArkTS)
npm run compile

# Native C++ compilation only
npm run compile:native

# ArkTS compilation only
npm run compile:ets

# Test compilation and execution
npm run test

# Demo compilation and execution
npm run demo

# Run tests (requires compilation)
npm run run:test

# Run demo (requires compilation)
npm run run:demo

# Reinstall and regenerate bindings
npm run reinstall:regenerate
```

### Build Process

**Native bindings (build-native.mjs flow):**
1. `node ../scripts/build-native.mjs .` generates `build/<target>.ini` and runs `meson setup` into `build/<target>/`
2. `meson compile` builds the C++ shared library (`libLibcNativeModule.so`)
3. `meson install` places it in `prebuilts/<target>/`

**ArkTS compilation (Panda SDK flow):**
1. `es2panda` compiles ArkTS (.ets) files to ABC bytecode
2. `ark_link` links multiple ABC files into a single module
3. Output is placed in `build/abc/` directory

**Test execution:**
1. Tests are compiled separately with test configuration
2. `ark` runtime executes test ABC with native library loaded
3. Test output shows results via console

## API Overview

### Libc Interface (`Libc.idl`)
- Error handling: `errno()`, `strerror()`, `strerror_current()`
- Standard file descriptors: `STDIN_FILENO`, `STDOUT_FILENO`, `STDERR_FILENO`
- Stdio modes: `READ`, `WRITE`, `APPEND`, etc.

### File Interface (`File.idl`)
- File operations: `open()`, `fromFd()`, `close()`
- I/O operations: `read()`, `write()`
- File positioning: `seek()`, `tell()`
- File management: `truncate()`, `sync()`, `stat()`, `dup()`
- File descriptor access: `getFd()`

### Stdio Interface (`Stdio.idl`)
- Stream operations: `fopen()`, `fromFile()`, `fclose()`
- Buffered I/O: `fread()`, `fwrite()`
- Stream positioning: `fseek()`, `ftell()`
- Error handling: `feof()`, `ferror()`, `clearerr()`
- Buffer management: `fflush()`
- File descriptor: `fileno()`

### Dir Interface (`Dir.idl`)
- Directory operations: `opendir()`, `closedir()`, `readdir()`, `rewinddir()`
- File system operations: `mkdir()`, `rmdir()`, `unlink()`, `rename()`
- File information: `stat()`, `lstat()`

### Constants
- `OpenFlags`: File open constants (`O_RDONLY`, `O_CREAT`, `O_TRUNC`, etc.)
- `SeekFlags`: Seek position constants (`SEEK_SET`, `SEEK_CUR`, `SEEK_END`)
- `FileMode`: Permission bits (`S_IRUSR`, `S_IWUSR`, `S_IXUSR`, etc.)

## Development Workflow

### Setting Up Development Environment
2. **Build dependencies**: Run `npm run compile:deps` to build required modules
3. **Install Panda SDK**: The build scripts handle SDK installation automatically

### Making Changes
1. **Modify IDL files** in `idl/libc/` to change the API interface
2. **Update native implementations** in `src/cpp/` to match IDL changes
3. **Regenerate bindings**: Run `npm run idl2peer` after IDL changes
4. **Update tests** in `test/` to cover new functionality
5. **Update demo** in `demo/` to demonstrate new features

### Testing Changes
1. **Run tests**: `npm run test` (compiles and runs all tests)
2. **Run demo**: `npm run demo` (compiles and runs the demo application)
3. **Check native compilation**: `npm run compile:native` (native only)
4. **Check ArkTS compilation**: `npm run compile:ets` (ArkTS only)

### Debugging
- **Native compilation errors**: Check `build/<target>/meson-logs/`
- **ArkTS compilation errors**: Check es2panda output
- **Runtime errors**: Check ark runtime output with `LD_LIBRARY_PATH` set
- **Test failures**: Run individual test files with modified test runner

## Architecture Notes

### Resource Management
- All handle-based interfaces extend `Finalizable` for automatic cleanup
- Native resources (file descriptors, FILE* pointers, DIR* pointers) are wrapped in C++ structures
- Finalizers ensure native resources are released when ArkTS objects are garbage collected

### Buffer Handling
- Uses `KInteropBuffer` for data exchange between ArkTS and native code
- Buffer size validation performed in native implementations
- Memory safety ensured through proper bounds checking

### Error Handling
- Native errors converted to return codes consistent with libc conventions
- `errno` values preserved across native calls
- Error messages available via `strerror()` and `strerror_current()`

### Thread Safety
- Native implementations assume single-threaded access from ArkTS
- No internal locking for performance
- Concurrent access from multiple ArkTS threads not supported

## Integration with Other Modules

The libc module follows the same patterns as other ArkTS native modules:
- **curl module**: Similar IDL structure and build configuration
- **graphics module**: Same Panda SDK compilation flow
- **interop module**: Uses same KOALA interop framework

## Troubleshooting

### Common Issues

1. **IDL generation fails**: Check IDL syntax and imports, ensure Finalizable.idl exists
2. **Native compilation fails**: Check meson dependencies and include paths
3. **ArkTS compilation fails**: Check Panda SDK installation and stdlib paths
4. **Runtime library loading fails**: Ensure the native library is staged into `arktsx/.packages/` (the `copy` script) and `LD_LIBRARY_PATH` includes it
5. **Tests fail to run**: Check ABC linking includes all required modules

### Environment Variables
- `LD_LIBRARY_PATH`: Must include path to native shared library
- `PANDA_SDK_VERSION`: Controls Panda SDK version (default: "next")

## Resources

- [Koala ArkTS Framework](../CLAUDE.md) - Main project documentation
- Existing modules (`arktsx/curl`, `arktsx/graphics`) - Reference implementations
- Panda SDK documentation in node_modules/@panda/sdk/