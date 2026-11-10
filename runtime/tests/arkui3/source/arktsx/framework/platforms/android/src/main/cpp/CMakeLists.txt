cmake_minimum_required(VERSION 3.22.1)
project("Arkui3Activity")

find_package(game-activity REQUIRED CONFIG)

# The package roots, in the layout this file ships in: one directory of packages —
# <repo>/arktsx, or <sdk>/packages — six levels up from this file
# (<packages>/<pkg>/platforms/android/src/main/cpp).
set(libsDir ${CMAKE_CURRENT_SOURCE_DIR}/../../../../../..)

# Android graphics backend selection: 'skia' (default) or 'android-graphics'.
# The macro selects the API shape the app is compiled against; the library itself
# is the package's prebuilt (below), so a backend other than the one baked into it
# has to be built into arktsx/graphics' prebuilts first.
set(ARKUI3_ANDROID_BACKEND "skia" CACHE STRING "Android graphics backend: skia or android-graphics")

# One module is linked, the rest are not.
#
# The shell calls graphics' C++ API directly — engine.h's getEngine(),
# Engine::initEGLContext/destroySurface/resizeSurface/deinit, EnterApplication,
# StopApplication — and the NDK links with --no-undefined, so graphics has to be
# a link input. It is the package's prebuilt (built by `npm run
# compile:native:android-arm64` through arktsx/scripts/build-native.mjs into
# prebuilts/<target>/, and shipped by the SDK), and the declaration in the
# package's hook/build.yml is what puts the same file in the APK.
#
# The other modules are never referenced from here: each declares its slice in
# hook/build.yml, the arkts.android.app Gradle plugin collects them into the
# APK's jniLibs/arm64-v8a, and the runtime loads them from there.
set(graphicsPrebuilt ${libsDir}/graphics/prebuilts/android-arm64)

if(NOT EXISTS ${graphicsPrebuilt}/libGraphicsNativeModule.so)
    message(FATAL_ERROR
        "Missing native module libGraphicsNativeModule.so.\n"
        "  Expected: ${graphicsPrebuilt}/libGraphicsNativeModule.so\n"
        "  Build it with: (cd ${libsDir}/graphics && npm run compile:native:android-arm64)\n"
        "  The Android native job builds every package's hook/build.yml slice.")
endif()

add_library(graphicsNativeModule STATIC IMPORTED)
set_target_properties(graphicsNativeModule PROPERTIES
    IMPORTED_LOCATION ${graphicsPrebuilt}/libGraphicsNativeModule.so
)

set(CMAKE_SHARED_LINKER_FLAGS
    "${CMAKE_SHARED_LINKER_FLAGS} -u Java_com_google_androidgamesdk_GameActivity_initializeNativeCode")

if(DEFINED ARKUI3_APP_ENTRY)
    add_definitions(-DARKUI3_APP_ENTRY="${ARKUI3_APP_ENTRY}")
else()
    add_definitions(-DARKUI3_APP_ENTRY="")
endif()

# Define USE_ANDROID_GRAPHICS for android-graphics backend
if(ARKUI3_ANDROID_BACKEND STREQUAL "android-graphics")
    add_definitions(-DUSE_ANDROID_GRAPHICS)
endif()

add_library(${CMAKE_PROJECT_NAME} SHARED
    AndroidOut.cpp
    AssetLoader.cpp
    main.cpp
)

target_include_directories(${CMAKE_PROJECT_NAME} PRIVATE
    ${graphicsPrebuilt}/include
)

target_link_libraries(${CMAKE_PROJECT_NAME}
    graphicsNativeModule
    game-activity::game-activity_static
    EGL
    GLESv3
    jnigraphics
    camera2ndk
    mediandk
    nativewindow
    android
    log
)
