# arktsx.ui — macos plugin providing the generic application launcher.
#
# The launcher is a static library consumed by the runner executable; its
# headers are staged into the application's ephemeral tree by `arkui3 tool
# assemble`. ARKUI3_APP_ENTRY is set at the application's top-level
# CMakeLists.txt (through arkui/ephemeral/generated_config.cmake).

add_library(arktsx_ui_plugin STATIC launcher.cc)

target_compile_definitions(arktsx_ui_plugin PRIVATE
  "ARKUI3_APP_ENTRY=\"${ARKUI3_APP_ENTRY}\"")
