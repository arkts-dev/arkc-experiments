# The runner executable: main() delegates to the framework launcher
# (ArkUi3LauncherMain). The launcher target is supplied by the arktsx.ui plugin
# and linked by the plugin loop in the parent scope.

add_executable(${BINARY_NAME} main.cc)

# Framework headers staged by `arkui3 tool assemble` (ephemeral/arkui_linux).
target_include_directories(${BINARY_NAME} PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/../arkui/ephemeral/arkui_linux")

# The staged assets and native libraries must exist before the executable links.
add_dependencies(${BINARY_NAME} arkui3_assemble)

target_link_libraries(${BINARY_NAME} PRIVATE arkui3_runtime pthread dl)

set_target_properties(${BINARY_NAME} PROPERTIES
  BUILD_RPATH "$ORIGIN/lib"
  INSTALL_RPATH "$ORIGIN/lib")
