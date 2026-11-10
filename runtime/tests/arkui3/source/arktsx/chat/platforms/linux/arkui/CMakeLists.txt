# Platform core for ArkUI3 linux applications.
#
# The heavy lifting is delegated to `arkui3 tool assemble` (the linux analog of
# `flutter assemble`): it compiles the app .abc, copies the declared assets and
# the hook-declared native libraries into the build directory, stages the
# framework headers into arkui/ephemeral/arkui_linux/, and stages the Panda
# runtime libraries into <binary_dir>/lib. This file owns the build ordering
# and the bundle install rules.

set(ARKUI3_STAGING_ASSETS_DIR "${CMAKE_BINARY_DIR}/assets")
set(ARKUI3_STAGING_LIB_DIR "${CMAKE_BINARY_DIR}/lib")
file(MAKE_DIRECTORY "${ARKUI3_STAGING_ASSETS_DIR}" "${ARKUI3_STAGING_LIB_DIR}")

# Runs on every build; the tool is incremental internally (resource plugin,
# hook outputs, copy-if-different).
add_custom_target(arkui3_assemble ALL
  COMMAND ${CMAKE_COMMAND} -E env ARKUI3_BUILD_MODE=${ARKUI3_BUILD_MODE}
          ${ARKUI3_TOOL_COMMAND} tool assemble "${ARKUI3_APP_DIR}" "${CMAKE_BINARY_DIR}"
            --platform linux --arch "${ARKUI3_TARGET_ARCH}"
  COMMENT "Assembling ArkTS assets, headers and Panda runtime (arkui3 tool assemble)"
  VERBATIM)

# Runtime library interface for the executable: libarkruntime.so is staged into
# ARKUI3_STAGING_LIB_DIR by the assemble step and linked by name so its
# DT_NEEDED entry survives --as-needed (the launcher dlopens it through
# PandaVMLoader); the bundle RUNPATH ($ORIGIN/lib) resolves it and its siblings.
add_library(arkui3_runtime INTERFACE)
target_link_directories(arkui3_runtime INTERFACE "${ARKUI3_STAGING_LIB_DIR}")
target_link_libraries(arkui3_runtime INTERFACE arkruntime)
target_link_options(arkui3_runtime INTERFACE "-Wl,--no-as-needed")

# Bundle contents. install() runs after the assemble target (install depends on
# all), so both staging directories are populated.
install(DIRECTORY "${ARKUI3_STAGING_ASSETS_DIR}/" DESTINATION "assets"
        USE_SOURCE_PERMISSIONS COMPONENT Runtime)
install(DIRECTORY "${ARKUI3_STAGING_LIB_DIR}/" DESTINATION "lib" COMPONENT Runtime)
