# Platform core for ArkUI3 macOS applications.
#
# The heavy lifting is delegated to `arkui3 tool assemble` (the macos analog of
# `flutter assemble`): it compiles the app .abc, copies the declared assets and
# the hook-declared native libraries into the build directory, stages the
# framework headers into arkui/ephemeral/arkui_macos/, and stages the Panda
# runtime dylibs into <binary_dir>/lib. This file owns the build ordering and
# the bundle install rules.

set(ARKUI3_STAGING_ASSETS_DIR "${CMAKE_BINARY_DIR}/assets")
set(ARKUI3_STAGING_LIB_DIR "${CMAKE_BINARY_DIR}/lib")
file(MAKE_DIRECTORY "${ARKUI3_STAGING_ASSETS_DIR}" "${ARKUI3_STAGING_LIB_DIR}")

# Runs on every build; the tool is incremental internally (resource plugin,
# hook outputs, copy-if-different).
add_custom_target(arkui3_assemble ALL
  COMMAND ${CMAKE_COMMAND} -E env ARKUI3_BUILD_MODE=${ARKUI3_BUILD_MODE}
          ${ARKUI3_TOOL_COMMAND} tool assemble "${ARKUI3_APP_DIR}" "${CMAKE_BINARY_DIR}"
            --platform macos --arch "${ARKUI3_TARGET_ARCH}"
  COMMENT "Assembling ArkTS assets, headers and Panda runtime (arkui3 tool assemble)"
  VERBATIM)

# Runtime library interface for the executable. Unlike linux there is no
# link-by-name libarkruntime here: the framework launcher dlopens
# <bundle>/lib/libarkruntime.dylib at runtime (appLibPath), and the dylib's own
# @loader_path/. rpath resolves its siblings. The target stays so runner
# templates are platform-parallel and future link needs have a home.
add_library(arkui3_runtime INTERFACE)

# Bundle contents. install() runs after the assemble target (install depends on
# all), so both staging directories are populated.
install(DIRECTORY "${ARKUI3_STAGING_ASSETS_DIR}/" DESTINATION "assets"
        USE_SOURCE_PERMISSIONS COMPONENT Runtime)
install(DIRECTORY "${ARKUI3_STAGING_LIB_DIR}/" DESTINATION "lib" COMPONENT Runtime)
