# ArkUI3 macos plugin scaffold for {{packageName}}.
#
# A "plugin" is any package in the dependency graph that ships a
# platforms/macos/CMakeLists.txt. Applications resolve plugins through
# platforms/macos/arkui/generated_plugins.cmake, link <id>_plugin and install
# the files listed in <id>_bundled_libraries into their bundle's lib/.
#
# A linked shared/module target is bundled through its target file, and the
# generated loop installs a <name>.dylib symlink to it (dyld resolves the
# module's @rpath LC_ID while the VM dlopens the .so name).

string(MAKE_C_IDENTIFIER "{{packageName}}" plugin_id)

# Interface target when the package has no native code of its own; switch to
# add_library(... SHARED ...) or an IMPORTED target when it grows some.
add_library(${plugin_id}_plugin INTERFACE)

# Prebuilt shared libraries to bundle. They are loaded by name through the VM,
# so listing them here is what places them next to the other native modules.
# PARENT_SCOPE makes the value visible to the application's plugin loop:
#   set(${plugin_id}_bundled_libraries
#     "${CMAKE_CURRENT_SOURCE_DIR}/../../prebuilts/<target>/lib{{libraryName}}NativeModule.so"
#     PARENT_SCOPE)
#
# Native modules usually need no plugin file at all: build-native.mjs installs
# them under prebuilts/<target>/ and hook/build.yml is what delivers them to the
# bundle. Keep this file only when the package must contribute a linkable target.
set(${plugin_id}_bundled_libraries "" PARENT_SCOPE)
