# Copyright (c) 2025 Huawei Device Co., Ltd.
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

project('LibcNativeModule', 'c', 'cpp',
    version: '0.1',
    default_options: ['cpp_std=c++17', 'buildtype=release']
)

library_name = 'LibcNativeModule'

source_dir = meson.current_source_dir()

# Platform detection, declared on demand — only what this package actually asks
# about. Meson reports every Apple target as system 'darwin' and separates them
# by subsystem (meson >= 1.2); the method raises when a cross file leaves the
# field out, and ours always set it.
system = target_machine.system()
subsystem = system == 'darwin' ? target_machine.subsystem() : system
is_linux = system == 'linux'
is_macos = system == 'darwin' and subsystem == 'macos'
is_ios = system == 'darwin' and (subsystem == 'ios' or subsystem == 'ios-simulator')
is_windows = system == 'windows'
is_ohos = system == 'ohos'
is_android = system == 'android'

# The target's macros and the interop headers come from the machine file's
# [properties], so the platform table lives in arktsx/scripts/cross/ instead of
# being restated here. Every path this package is built by — build-native.mjs,
# the Android native job — goes through generate-cross.mjs and carries them.
# Configure with a machine file:
#     node ../scripts/generate-cross.mjs --platform linux --output .
#     meson setup build/native --native-file ./linux-x64.ini
interop_src = meson.get_external_property('interop_src', '')
if interop_src == ''
    error('No machine file: configure with --native-file or --cross-file (see arktsx/scripts/generate-cross.mjs).')
endif
platform_defines = meson.get_external_property('platform_defines', [])

if is_macos or is_ios
    add_languages('objcpp')
endif

src = 'src/cpp'

sources = [
    # Interop
    interop_src / 'common-interop.cpp',
    interop_src / 'callback-resource.cpp',
    interop_src / 'interop-logging.cpp',
    interop_src / 'types/signatures.cpp',

    # Libc implementations
    src / 'libc-interop.cc',
    src / 'Libc.cc',
    src / 'File.cc',
    src / 'Stdio.cc',
    src / 'Dir.cc',
    src / 'Mmap.cc',
    src / 'Platform.cc',
]

include_dirs = [
    src,
    interop_src,
    interop_src / 'types',
]

include_dirs_ani = [
    interop_src / 'ani',
    interop_src / 'ani/panda'
]

if is_ohos
    include_dirs += [
        interop_src / 'ohos',
    ]
endif

sources_ani = [
    interop_src / 'ani/convertors-ani.cpp',
]

cflags = [
    '-DINTEROP_LIBRARY_NAME=' + library_name,
    '-DKOALA_INTEROP_MODULE=' + library_name,
    '-Wno-non-virtual-dtor',
    '-fno-rtti',
    '-Wall',
    '-Wno-unused-function',
    '-Wno-unused-variable',
    '-Wno-error=attributes'
] + platform_defines

cflags_ani = [ '-DKOALA_ANI' ]

# No external dependency needed for libc
deps = []

# Install at the prefix root. The caller owns the prefix, so one project can be
# built for several targets without their outputs overwriting each other:
# build-native.mjs passes prebuilts/<target>, and the npm scripts below pass
# build/ for the host build and build-ohos-arm64/ for the OHOS one.
# An absolute install_dir here would override --prefix and defeat that.
#
# The platform macros are not set here either — they arrive through the machine
# file's [properties] (see the platform table in arktsx/scripts/cross/). What is
# spelled out is the file name: meson's defaults would make the Apple targets
# .dylib and drop the lib prefix on Windows, while every consumer (PandaVM, the
# SDK's collectors, the hooks) looks for lib<Name>.so / lib<Name>.dll.
if is_linux
    platform_prefix = 'lib'
    platform_suffix = 'so'
endif

if is_macos
    platform_prefix = 'lib'
    platform_suffix = 'so'
endif

if is_ios
    platform_prefix = 'lib'
    platform_suffix = 'so'
endif

if is_ohos
    platform_prefix = 'lib'
    platform_suffix = 'so'
endif

if is_android
    platform_prefix = 'lib'
    platform_suffix = 'so'
endif

if is_windows
    platform_prefix = 'lib'
    platform_suffix = 'dll'
endif

# Set linker options (-L and -l)

ldflags = []

if is_linux
    ldflags += [
        '-fPIC',
        '-shared',
        '-lpthread',
        '-ldl'
    ]
elif is_macos
    ldflags += [
        '-fPIC',
        '-shared',
        '-lpthread',
        '-framework', 'Metal',
        '-framework', 'AppKit'
    ]
elif is_ios
    ldflags += [
        '-fPIC',
        '-shared',
        '-lpthread',
        # NOTE: install_name is spelled .so, not the .dylib meson names the file,
        # because PandaVM loads modules as .so and both dyld and PandaVM must
        # resolve to the same file to avoid loading it twice.
        '-Wl,-install_name,@rpath/lib' + library_name + '.so',
        '-Wl,-rpath,@loader_path'
    ]
elif is_windows
    ldflags += [
        '-lwinpthread'
    ]
endif

if is_ohos
    ldflags = [
        '-lhilog_ndk.z',
        '-lace_ndk.z',
        '-lace_napi.z',
        '-luv',
        '-static-libstdc++'
    ]
endif

shared_library(library_name,
    sources + sources_ani,
    override_options: [
        'b_lundef=false',
    ],
    install: true,
    name_prefix: platform_prefix,
    name_suffix: platform_suffix,
    include_directories: include_dirs + include_dirs_ani,
    install_dir: '',
    cpp_args: cflags + cflags_ani,
    link_args: ldflags,
    dependencies: deps
)
