# The runner executable: main() delegates to the framework launcher
# (ArkUi3LauncherMain). The launcher target is supplied by the arktsx.ui plugin
# and linked by the plugin loop in the parent scope.

add_executable(${BINARY_NAME} main.cc)

# Framework headers staged by `arkui3 tool assemble` (ephemeral/arkui_macos).
target_include_directories(${BINARY_NAME} PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/../arkui/ephemeral/arkui_macos")

# The staged assets and native libraries must exist before the executable links.
add_dependencies(${BINARY_NAME} arkui3_assemble)

target_link_libraries(${BINARY_NAME} PRIVATE arkui3_runtime)

# The bundle's lib/ holds libarkruntime.dylib and the native modules; the
# launcher dlopens libarkruntime.dylib from there and dyld resolves the linked
# plugin modules (@rpath/lib<X>.dylib) through this rpath. The build-tree binary
# is never executed (assemble/install produce the only run location), so build
# with the install rpath directly — the install step then has no rpath to
# rewrite and cannot fail on the linked plugin's build-tree directory
# (install_name_tool: no LC_RPATH load command with path ...).
set_target_properties(${BINARY_NAME} PROPERTIES
  BUILD_WITH_INSTALL_RPATH TRUE
  INSTALL_RPATH "@executable_path/lib")
