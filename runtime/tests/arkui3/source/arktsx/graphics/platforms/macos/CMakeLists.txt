# arktsx.graphics — macos plugin providing libGraphicsNativeModule.so.
#
# The module hosts the Panda VM loader the framework launcher calls
# (LoadVirtualMachine), so the executable links it directly. dyld resolves the
# link through the module's LC_ID install name (@rpath/libGraphicsNativeModule
# .dylib), so the generated plugin loop installs a .dylib symlink next to the
# .so the VM dlopens by name. The imported target's file is bundled
# automatically by the generated plugin loop.
#
# build-native.mjs installs the library into prebuilts/darwin-macos-<arch>/ —
# the same file the hook declares for the bundle's lib/.
set(_LIB_ARCH "arm64")
if(CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|amd64)$")
  set(_LIB_ARCH "x64")
endif()
set(_SO "${CMAKE_CURRENT_SOURCE_DIR}/../../prebuilts/darwin-macos-${_LIB_ARCH}/libGraphicsNativeModule.so")
if(NOT EXISTS "${_SO}")
  message(FATAL_ERROR
    "libGraphicsNativeModule.so not found under ${CMAKE_CURRENT_SOURCE_DIR}/../.. — "
    "run: npm run compile:native:darwin-macos-arm64 -C arktsx/graphics")
endif()

add_library(arktsx_graphics_plugin SHARED IMPORTED GLOBAL)
set_target_properties(arktsx_graphics_plugin PROPERTIES
  IMPORTED_LOCATION "${_SO}")

set(arktsx_graphics_bundled_libraries "" PARENT_SCOPE)
