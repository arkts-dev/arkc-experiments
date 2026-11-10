# Cross-compilation toolchain for linux/x64. Host-native builds do not load
# this file; configure explicitly with
#   cmake -S platforms/linux -B build/x64/debug \
#         -DCMAKE_TOOLCHAIN_FILE=platforms/linux/linux_x64.cmake
# Requires the x86_64 cross toolchain, e.g. on Debian/Ubuntu (arm64 host):
#   sudo apt install gcc-x86-64-linux-gnu g++-x86-64-linux-gnu
# When the cross packages are not installed system-wide, override the
# compilers and point CMAKE_SYSROOT at the target sysroot (and restrict the
# find modes so host headers/libraries are not picked up):
#   set(CMAKE_C_COMPILER   <cross-gcc>)
#   set(CMAKE_CXX_COMPILER <cross-g++>)
#   set(CMAKE_SYSROOT      /path/to/x86_64/sysroot)
#   set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)
#   set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)
#   set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)

set(CMAKE_SYSTEM_NAME Linux)
set(CMAKE_SYSTEM_PROCESSOR x86_64)
set(ARKUI3_TARGET_ARCH x64)

set(CMAKE_C_COMPILER x86_64-linux-gnu-gcc)
set(CMAKE_CXX_COMPILER x86_64-linux-gnu-g++)
