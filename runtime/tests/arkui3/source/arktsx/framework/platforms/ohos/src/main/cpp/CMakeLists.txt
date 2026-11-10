# Copyright (c) 2022-2026 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
# http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

# the minimum version of CMake.
cmake_minimum_required(VERSION 3.5.0)
project(app)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})
set(CMAKE_CXX_STANDARD 17)

# Ensure the native library finds its sibling .so files on the device.
# Without this, CMake encodes build-machine absolute paths in RUNPATH,
# which don't exist on the device and cause the linker to fail.
set(CMAKE_BUILD_RPATH "$ORIGIN")
set(CMAKE_INSTALL_RPATH "$ORIGIN")
if(DEFINED PACKAGE_FIND_FILE)
    include(${PACKAGE_FIND_FILE})
endif()

set(ARKUI3_PROJECT_ROOT "${NATIVERENDER_ROOT_PATH}/../../../../../../..")

set(ARKUI3_GRAPHICS_PATH "$ENV{ARKUI3_GRAPHICS_PATH}")
if("${ARKUI3_GRAPHICS_PATH}" STREQUAL "")
    set(ARKUI3_GRAPHICS_PATH "${ARKUI3_PROJECT_ROOT}/arktsx/graphics")
endif()

set(SKIA_PATH "$ENV{SKIA_PATH}")
if("${SKIA_PATH}" STREQUAL "")
    set(SKIA_PATH "${ARKUI3_GRAPHICS_PATH}/subprojects/skia/prebuilt/m152-2a9b593bab/Release-ohos-arm64-musl")
endif()

set(INTEROP_PATH "$ENV{INTEROP_PATH}")
if("${INTEROP_PATH}" STREQUAL "")
    set(INTEROP_PATH "${ARKUI3_PROJECT_ROOT}/node_modules/@koalaui/interop")
endif()

add_definitions(
    -DKOALA_ANI
    -DKOALA_OHOS=1
    -DSK_ALLOW_STATIC_GLOBAL_INITIALIZERS=1
    -DSK_FORCE_DISTANCE_FIELD_TEXT=0
    -DSK_GAMMA_APPLY_TO_A8
    -DSK_GAMMA_SRGB
    -DSK_SCALAR_TO_FLOAT_EXCLUDED
    -DSK_SUPPORT_GPU=1
    -DSK_GL
    -DSK_GANESH
    -DSK_SHAPER_HARFBUZZ_AVAILABLE
    -DSK_UNICODE_AVAILABLE
    -DSK_SUPPORT_OPENCL=0
    -DSK_UNICODE_AVAILABLE
    -DU_DISABLE_RENAMING
    -DSK_USING_THIRD_PARTY_ICU
    -DSK_BUILD_FOR_OHOS
    -DINTEROP_LIBRARY_NAME=arktsxcomponent
    -DKOALA_INTEROP_MODULE=arktsxcomponent)

add_library(arktsxcomponent SHARED arktsxcomponent.cpp kbd-utils.cpp pasteboard.cpp keyboard.cpp arktsx-a11y.cpp)

target_include_directories(arktsxcomponent PUBLIC
    ${NATIVERENDER_ROOT_PATH}
    ${NATIVERENDER_ROOT_PATH}/include
    ${ARKUI3_GRAPHICS_PATH}/src/cpp
    ${ARKUI3_GRAPHICS_PATH}/src/cpp/a11y
    ${ARKUI3_GRAPHICS_PATH}/src/cpp/ohos
    ${INTEROP_PATH}/src/cpp/
    ${INTEROP_PATH}/src/cpp/ani
    ${INTEROP_PATH}/src/cpp/ani/panda
    ${INTEROP_PATH}/src/cpp/ohos
    ${INTEROP_PATH}/src/cpp/types)

if (DEFINED ENV{GRAPHICS_ENGINE})
    message("Using GRAPHICS_ENGINE=$ENV{GRAPHICS_ENGINE}")
    target_include_directories(arktsxcomponent AFTER PUBLIC
        ${ARKUI3_GRAPHICS_PATH}/src/cpp/rosen
    )
else()
    message("Using SKIA engine")
    target_include_directories(arktsxcomponent AFTER PUBLIC
        ${ARKUI3_GRAPHICS_PATH}/src/cpp/skia
        ${SKIA_PATH}
        ${SKIA_PATH}/include
        ${SKIA_PATH}/include/codec
        ${SKIA_PATH}/include/core
        ${SKIA_PATH}/include/effects
        ${SKIA_PATH}/modules/skparagraph/include
        ${SKIA_PATH}/modules/skshaper/include
        ${SKIA_PATH}/modules/svg/include
        ${SKIA_PATH}/third_party/icu
    )
endif()

find_library(hilog-lib hilog_ndk.z)
find_library(inputmethod-lib ohinputmethod)
find_library(windowmanager-lib native_window_manager)
find_library(pasteboard-lib pasteboard)
find_library(udmf-lib udmf)

target_link_libraries(arktsxcomponent PUBLIC ${hilog-lib})
target_link_libraries(arktsxcomponent PUBLIC libace_ndk.z.so)
target_link_libraries(arktsxcomponent PUBLIC libace_napi.z.so)
target_link_libraries(arktsxcomponent PUBLIC ${ARKUI3_GRAPHICS_PATH}/prebuilts/ohos-arm64/libGraphicsNativeModule.so)
target_link_libraries(arktsxcomponent PUBLIC libEGL.so)
target_link_libraries(arktsxcomponent PUBLIC libGLESv3.so)
target_link_libraries(arktsxcomponent PUBLIC ${inputmethod-lib})
target_link_libraries(arktsxcomponent PUBLIC ${windowmanager-lib})
target_link_libraries(arktsxcomponent PUBLIC ${pasteboard-lib})
target_link_libraries(arktsxcomponent PUBLIC ${udmf-lib})
