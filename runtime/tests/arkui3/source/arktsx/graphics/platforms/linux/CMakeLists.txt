# arktsx.graphics — linux plugin providing libGraphicsNativeModule.so.
#
# The module hosts the Panda VM loader the framework launcher calls
# (LoadVirtualMachine), so the executable links it directly. The imported
# target's file is bundled automatically by the generated plugin loop.
#
# build-native.mjs installs the library into prebuilts/linux-<arch>/ — the same
# file the hook declares for the bundle's lib/.

string(MAKE_C_IDENTIFIER "arktsx.graphics" plugin_id)

if(CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|amd64)$")
  set(_LIB_ARCH "x64")
elseif(CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64)$")
  set(_LIB_ARCH "arm64")
else()
  set(_LIB_ARCH "${CMAKE_SYSTEM_PROCESSOR}")
endif()

set(_SO "${CMAKE_CURRENT_SOURCE_DIR}/../../prebuilts/linux-${_LIB_ARCH}/libGraphicsNativeModule.so")
if(NOT EXISTS "${_SO}")
  message(FATAL_ERROR
    "libGraphicsNativeModule.so not found under ${CMAKE_CURRENT_SOURCE_DIR}/../.. — "
    "run: npm run compile:native:linux-${_LIB_ARCH} -C arktsx/graphics")
endif()

add_library(${plugin_id}_plugin SHARED IMPORTED GLOBAL)
set_target_properties(${plugin_id}_plugin PROPERTIES
  IMPORTED_LOCATION "${_SO}")

set(${plugin_id}_bundled_libraries "" PARENT_SCOPE)
