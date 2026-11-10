# Copyright (c) 2026 Huawei Device Co., Ltd.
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

project('SqliteNativeModule', 'c', 'cpp',
    version: '0.1',
    default_options: ['cpp_std=c++17', 'buildtype=release']
)

source_dir = meson.current_source_dir()
library_name = 'SqliteNativeModule'

archs = { 'x86_64': 'x64', 'aarch64': 'arm64', 'armv7-a': 'arm32', 'wasm32': 'wasm' }

fs = import('fs')

# meson has no 'macos' or 'ios' system: every Apple target is 'darwin', told
# apart by subsystem (meson >= 1.2) — macos, ios, ios-simulator. Other systems
# have no subsystem of their own, and the method raises when one is not set, so
# the system name stands in for it.
system = target_machine.system()
subsystem = system == 'darwin' ? target_machine.subsystem() : system

# Output naming, kept from when ios was a system of its own: the simulator
# writes 'ios' too. Meson forbids nested ternaries, hence the lookup table.
apple_os = { 'macos': 'macos', 'ios': 'ios', 'ios-simulator': 'ios' }
os = system == 'darwin' ? apple_os.get(subsystem, subsystem) : system
arch = target_machine.cpu()
arch = archs.get(arch, arch)

is_linux = system == 'linux'
is_macos = system == 'darwin' and subsystem == 'macos'
is_ios = system == 'darwin' and (subsystem == 'ios' or subsystem == 'ios-simulator')
is_windows = system == 'windows'
is_ohos = system == 'ohos'
is_android = system == 'android'
is_desktop = is_linux or is_macos or is_windows

# The target's macros and the interop headers come from the machine file's
# [properties], so the platform table lives in arktsx/scripts/cross/ instead of
# being restated here. Configure through arktsx/scripts/build-native.mjs (or
# generate-cross.mjs), which always passes a machine file.
interop_src = meson.get_external_property('interop_src', '')
if interop_src == ''
    error('No machine file: configure with --native-file or --cross-file (see arktsx/scripts/build-native.mjs).')
endif
platform_defines = meson.get_external_property('platform_defines', [])
src = 'src/cpp'
third_party = '../../third-party'

sources = [
    # Interop
    interop_src / 'common-interop.cpp',
    interop_src / 'callback-resource.cpp',
    interop_src / 'interop-logging.cpp',
    interop_src / 'types/signatures.cpp',

    # SQLite native implementations
    src / 'sqlite-interop.cc',
    src / 'Database.cc',
    src / 'Statement.cc',

    # SQLite amalgamation — compiled directly from third-party
    third_party / 'sqlite/sqlite3.c',
]

include_dirs = [
    src,
    interop_src,
    interop_src / 'types',
    third_party / 'sqlite',
]

if is_ohos
    include_dirs += [
        interop_src / 'ohos',
    ]
endif

include_dirs_ani = [
    interop_src / 'ani',
    interop_src / 'ani/panda'
]

sources_ani = [
    interop_src / 'ani/convertors-ani.cpp'
]

# `-fsemantic-interposition` (added to cflags below) keeps the interop's
# PLT symbol interposition intact under LTO: without it clang's LTO binds
# AniExports::getInstance() locally, registrations land in a module-private
# registry, and the first native call fails with LinkerUnresolvedMethodError
# (see Build_System.md).
lto_flags = is_windows ? [] : ['-flto']

# SQLite compile-time defines (needed by both C and C++ compilers)
sqlite_defines = [
    '-DSQLITE_THREADSAFE=1',
    '-DSQLITE_ENABLE_FTS5',
    '-DSQLITE_ENABLE_COLUMN_METADATA',
    '-DSQLITE_USE_URI=1',
    '-DSQLITE_DEFAULT_CACHE_SIZE=-8000',
    '-DSQLITE_DEFAULT_PAGE_SIZE=4096',
    '-DSQLITE_DEFAULT_JOURNAL_SIZE_LIMIT=67108864',
]
# Apply to C compiler (sqlite3.c) and C++ compiler (our code)
add_project_arguments(sqlite_defines, language: 'c')
add_project_arguments(sqlite_defines, language: 'cpp')

cflags = [
    '-DINTEROP_LIBRARY_NAME=SqliteNativeModule',
    '-DKOALA_INTEROP_MODULE=SqliteNativeModule',
    '-Wno-non-virtual-dtor',
    '-fno-rtti',
    '-fno-ident',
    '-Wall',
    '-Wno-unused-function',
    '-Wno-unused-variable',
    '-Wno-error=attributes',
    '-fsemantic-interposition'
] + lto_flags

# With these flags gcc's mingw target falls back to SJLJ EH codegen,
# which cannot link against the SEH-based libgcc runtime.
if not is_windows
    cflags += ['-fno-unwind-tables', '-fno-asynchronous-unwind-tables']
endif

cflags_ani = [ '-DKOALA_ANI' ]

# No external dependencies — uses header-only sqlite3 amalgamation
deps = []

if is_linux
    platform_prefix = 'lib'
    platform_suffix = 'so'
endif

if is_macos
    platform_prefix = 'lib'
    # The panda virtual machine attempts to load native dependencies as .so files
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

# Set linker options
ldflags = []

if is_linux
    ldflags += [
        '-fPIC',
        '-shared',
        '-lpthread',
        '-lm',
        '-ldl'
    ] + lto_flags
elif is_macos
    ldflags += [
        '-fPIC',
        '-shared',
        '-lpthread'
    ]
elif is_ios
    ldflags += [
        '-fPIC',
        '-shared',
        '-lpthread',
        '-Wl,-install_name,@rpath/' + platform_prefix + library_name + '.so',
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
        '-luv',
        '-static-libstdc++'
    ]
endif

cflags += platform_defines

shared_library('SqliteNativeModule',
    sources + sources_ani,
    override_options: [
        'b_lundef=false',
    ],
    install: true,
    name_prefix: platform_prefix,
    name_suffix: platform_suffix,
    include_directories: include_dirs + include_dirs_ani,
    # Install at the prefix root: build-native.mjs passes prebuilts/<target>,
    # and a relative install_dir is what lets the same project build for
    # several targets without their outputs overwriting each other.
    install_dir: '',
    cpp_args: cflags + cflags_ani,
    link_args: ldflags,
    dependencies: deps
)
