# CollectNativeLibs.cmake — ArkUI3 SDK native library collector
#
# Reads package_graph.json and finds every SDK package that provides
# platforms/<os>/CMakeLists.txt, adding it as a subdirectory so the
# package's own CMake logic runs as part of this project's build.
#
# Packages that declare their libraries in hook/build.yml are collected by the
# platform runner instead (arktsx/sdk/cli/src/utils/hook-assets.ts, from
# prebuilts/<target>/). This collector covers the packages that still ship
# platforms/<os>/CMakeLists.txt — graphics and framework — and degrades to a
# no-op when it finds none.
#
# The OS and architecture are detected automatically from the host:
#   platforms/linux/  →  native/x64
#   platforms/macos/  →  native/arm64  (or native/x64 on Intel Mac)
#
# Usage in application's platforms/<os>/CMakeLists.txt:
#
#   include(path/to/arktsx/sdk/cmake/CollectNativeLibs.cmake)

# Guard: avoid re-processing when a dependency's CMakeLists.txt
# also includes this script (e.g. arktsx.chat/platforms/linux/).
if(DEFINED _ARKUI3_COLLECT_NATIVE_LIBS_INCLUDED)
  return()
endif()
set(_ARKUI3_COLLECT_NATIVE_LIBS_INCLUDED TRUE)

# Determine SDK root from this module's own location
# <SDK_ROOT>/arktsx/sdk/cmake/CollectNativeLibs.cmake → <SDK_ROOT>
get_filename_component(_COLLECT_DIR "${CMAKE_CURRENT_LIST_DIR}" ABSOLUTE)
get_filename_component(_SDK_ROOT "${_COLLECT_DIR}/../../.." ABSOLUTE)

if(NOT EXISTS "${_SDK_ROOT}")
  message(FATAL_ERROR "CollectNativeLibs: SDK root not found at ${_SDK_ROOT}")
endif()

# Detect platform and architecture from caller's location.
# CMAKE_SOURCE_DIR is the app's platforms/<os>/ directory.
get_filename_component(_PLATFORM "${CMAKE_SOURCE_DIR}" NAME)

# Map CMake system processor names to short architecture names
if(CMAKE_SYSTEM_PROCESSOR MATCHES "^(x86_64|amd64)$")
  set(_ARCH "x64")
elseif(CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64)$")
  set(_ARCH "arm64")
else()
  set(_ARCH "${CMAKE_SYSTEM_PROCESSOR}")
endif()

message(STATUS "[ArkUI3 SDK] Target: ${_PLATFORM}/${_ARCH}")

# Read package dependency graph
set(_PACKAGE_GRAPH_PATH "${CMAKE_SOURCE_DIR}/../../.arkts_tool/package_graph.json")

if(NOT EXISTS "${_PACKAGE_GRAPH_PATH}")
  # Fallback: resolve via workspace_ref.json
  # workspaceRoot is relative to .arkts_tool/ itself
  set(_ARKTS_TOOL_DIR "${CMAKE_SOURCE_DIR}/../../.arkts_tool")
  set(_WORKSPACE_REF "${_ARKTS_TOOL_DIR}/workspace_ref.json")
  if(NOT EXISTS "${_WORKSPACE_REF}")
    message(FATAL_ERROR "CollectNativeLibs: neither package_graph.json nor workspace_ref.json found in ${_ARKTS_TOOL_DIR}")
  endif()
  file(READ "${_WORKSPACE_REF}" _REF)
  string(JSON _WORKSPACE_ROOT GET "${_REF}" workspaceRoot)
  get_filename_component(_WORKSPACE_DIR "${_ARKTS_TOOL_DIR}/${_WORKSPACE_ROOT}" ABSOLUTE)
  set(_PACKAGE_GRAPH_PATH "${_WORKSPACE_DIR}/.arkts_tool/package_graph.json")
  if(NOT EXISTS "${_PACKAGE_GRAPH_PATH}")
    message(FATAL_ERROR "CollectNativeLibs: package_graph.json not found via workspace_ref.json at ${_PACKAGE_GRAPH_PATH}")
  endif()
  message(STATUS "[ArkUI3 SDK] Resolved package_graph via workspace_ref.json: ${_PACKAGE_GRAPH_PATH}")
endif()

file(READ "${_PACKAGE_GRAPH_PATH}" _GRAPH)

# Read the root application package name (e.g. "arktsx.hellow")
string(JSON _ROOTS GET "${_GRAPH}" roots)
string(JSON _APP_NAME GET "${_ROOTS}" 0)

string(JSON _PACKAGES GET "${_GRAPH}" packages)
string(JSON _NUM_PACKAGES LENGTH "${_PACKAGES}")
math(EXPR _NUM_PACKAGES "${_NUM_PACKAGES} - 1")

message(STATUS "[ArkUI3 SDK] Scanning for native packages (app: ${_APP_NAME})...")

# Native library output directory = <app>/platforms/<os>/build/native/<arch>/
# by default; the including project may override NATIVE_OUTPUT_DIR before the
# include to lay the tree out differently (e.g. build/lib/).
if(NOT DEFINED NATIVE_OUTPUT_DIR)
  set(NATIVE_OUTPUT_DIR "${CMAKE_SOURCE_DIR}/build/native/${_ARCH}"
      CACHE INTERNAL "Output directory for native .so files")
endif()
file(MAKE_DIRECTORY "${NATIVE_OUTPUT_DIR}")

foreach(_i RANGE ${_NUM_PACKAGES})
  string(JSON _PKG_NAME GET "${_PACKAGES}" ${_i} name)

  # Map npm-style package name to filesystem directory name
  if(_PKG_NAME MATCHES "^@koalaui/(.+)$")
    set(_PKG_DIR "koalaui-${CMAKE_MATCH_1}")
    set(_PKG_SHORT "${CMAKE_MATCH_1}")
  elseif(_PKG_NAME MATCHES "^arktsx\\.(.+)$")
    set(_PKG_DIR "${_PKG_NAME}")
    set(_PKG_SHORT "${CMAKE_MATCH_1}")
  else()
    continue()
  endif()

  # Try both SDK layout variants for the current platform
  set(_CMAKE_FILE "")

  # Dist layout: packages/<dir>/platforms/<os>/CMakeLists.txt
  if(NOT _CMAKE_FILE)
    set(_CANDIDATE "${_SDK_ROOT}/packages/${_PKG_DIR}/platforms/${_PLATFORM}/CMakeLists.txt")
    if(EXISTS "${_CANDIDATE}")
      set(_CMAKE_FILE "${_CANDIDATE}")
    endif()
  endif()

  # Dev layout: arktsx/<short>/platforms/<os>/CMakeLists.txt
  if(NOT _CMAKE_FILE)
    set(_CANDIDATE "${_SDK_ROOT}/arktsx/${_PKG_SHORT}/platforms/${_PLATFORM}/CMakeLists.txt")
    if(EXISTS "${_CANDIDATE}")
      set(_CMAKE_FILE "${_CANDIDATE}")
    endif()
  endif()

  if(_CMAKE_FILE)
    get_filename_component(_DIR "${_CMAKE_FILE}" DIRECTORY)
    message(STATUS "[ArkUI3 SDK]   ${_PKG_NAME}  →  ${_DIR}")
    add_subdirectory("${_DIR}" "${CMAKE_CURRENT_BINARY_DIR}/${_PKG_SHORT}")
  endif()
endforeach()
