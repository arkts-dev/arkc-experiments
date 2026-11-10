# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with the io module in this repository.

## Project Overview

This is the **io module** for ArkTS, providing high-level file system operations built on top of the low-level `arktsx.libc` bindings. The module offers convenient, synchronous file I/O functions similar to Node.js `fs` module.

## Directory Structure

- `lib/` - ArkTS source files
  - `fs.ets` - Main file system operations (readFileSync, writeFileSync)
  - `index.ets` - Module exports
- `test/` - Test suite
  - `fs.test.ets` - Tests for fs functions
  - `index.test.ets` - Test runner
  - `resources/` - Test resources
    - `test.txt` - Sample text file for I/O tests
- `demo/` - Example application
  - `lib/demo.ets` - Demonstration of io functionality
- `build/` - Build output directory
  - `abc/` - Compiled ArkTS bytecode
  - `abc-test/` - Compiled test bytecode
  - `abc-demo/` - Compiled demo bytecode

## Dependencies

- **Primary dependency**: `arktsx.libc` - Low-level file system bindings
- **Build dependencies**: Panda SDK, KOALA interop framework

## Build System

The project uses the Panda SDK (`es2panda` and `ark_link`) for ArkTS compilation. No native components are needed as this is a pure ArkTS library.

### Key Configuration Files

- `package.json` - Project metadata with build and test scripts
- `arkts.yml` - Module, dependency and test-target configuration

### Available Scripts (package.json)

```bash
# Clean build directories
npm run clean

# Compile libc dependency and io module
npm run compile

# Compile io module only
npm run compile:ets

# Compile and run tests
npm run test

# Compile and run demo
npm run demo

# Run tests (requires compilation)
npm run run:test

# Run demo (requires compilation)
npm run run:demo
```

### Build Process

**ArkTS compilation (Panda SDK flow):**
1. `es2panda` compiles ArkTS (.ets) files to ABC bytecode
2. `ark_link` links ABC files into a single module
3. Output is placed in `build/abc/` directory

**Dependency linking:**
- The `arktsx.libc` module is linked at test/demo level, not bundled into `io.abc`
- This prevents class redefinition errors and follows modular design

## API Overview

### fs Module (`fs.ets`)

```typescript
// Read entire file contents as string
export function readFileSync(filePath: String, encoding?: String): String

// Write string content to file (creates or overwrites)
export function writeFileSync(filePath: String, content: String, encoding?: String): String
```

**Features:**
- Synchronous file operations
- Automatic file opening/closing with proper error handling
- Basic UTF-8 text encoding (encoding parameter currently ignored)
- Proper resource cleanup via libc's `Finalizable` infrastructure
- Error messages via `Libc.strerror_current()`

**Error Handling:**
- Throws `Error` with descriptive messages on file system errors
- Includes libc error codes and messages where available

## Development Workflow

### Setting Up Development Environment
1. **Install dependencies**: Run `npm install` in the io directory
2. **Build libc dependency**: Ensure `arktsx.libc` is built (`npm run compile:libc`)
3. **Build io module**: Run `npm run compile` to build everything

### Making Changes
1. **Modify source files** in `lib/` to change functionality
2. **Update tests** in `test/` to cover new functionality
3. **Update demo** in `demo/` to demonstrate new features
4. **Run tests**: `npm run test` to verify changes

### Testing Changes
1. **Run tests**: `npm run test` (compiles and runs all tests)
2. **Run demo**: `npm run demo` (compiles and runs the demo application)
3. **Check compilation**: `npm run compile:ets` (ArkTS only)

## Architecture Notes

### Design Philosophy
- **High-level convenience**: Provides simple `readFileSync`/`writeFileSync` APIs
- **Built on solid foundations**: Uses battle-tested `arktsx.libc` bindings
- **Proper resource management**: Leverages libc's `Finalizable` base class
- **Error handling**: Preserves libc error codes and provides meaningful messages

### Implementation Details
- **Chunked reading**: Files are read in 4KB chunks to handle any size
- **Buffer conversion**: Manual ArrayBuffer ↔ String conversion for text data
- **File permissions**: Default permissions (0644) for created files
- **Encoding support**: Basic UTF-8 support (encoding parameter reserved for future)

### Resource Management
- All file descriptors are properly closed via `File.close()`
- Error paths ensure resources are cleaned up
- Uses libc's finalizer infrastructure for safety

## Integration with Other Modules

The io module follows the same patterns as other ArkTS modules:
- **libc module**: Direct dependency, provides low-level file operations
- **Similar modules**: Uses same build system and configuration patterns as `arktsx.libc`, `arktsx.curl`, etc.

## Troubleshooting

### Common Issues

1. **Class redefinition errors**: Ensure `arktsx.libc` is not linked multiple times
2. **File not found errors**: Check file paths and permissions
3. **Native module loading errors**: Ensure `LD_LIBRARY_PATH` includes `../.packages`, where every package stages its native library
4. **Compilation errors**: Check arktsconfig.json paths and dependencies

### Environment Variables
- `LD_LIBRARY_PATH`: Must include `../.packages`, where every package stages its native library

## Future Enhancements

Potential additions to the io module:
- Asynchronous file operations
- Additional file system functions (mkdir, unlink, stat, etc.)
- Binary file support (Buffer/ArrayBuffer interfaces)
- Stream-based reading/writing
- File system watching
- Proper encoding support (UTF-8, UTF-16, etc.)

## Resources

- [Koala ArkTS Framework](../../CLAUDE.md) - Main project documentation
- [libc module](../libc/CLAUDE.md) - Low-level file system bindings documentation
- Existing modules (`arktsx/libc`, `arktsx/curl`) - Reference implementations
- Panda SDK documentation in `node_modules/@panda/sdk/`