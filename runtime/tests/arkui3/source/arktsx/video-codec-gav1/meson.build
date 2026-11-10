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

project('VideoCodecGav1NativeModule', 'c', 'cpp',
    version: '0.1',
    default_options: ['cpp_std=c++17', 'buildtype=release']
)

source_dir = meson.current_source_dir()
library_name = 'VideoCodecGav1NativeModule'

archs = { 'x86_64': 'x64', 'aarch64': 'arm64', 'armv7-a': 'arm32', 'wasm32': 'wasm' }

fs = import('fs')

# meson has no 'macos' or 'ios' system: every Apple target is 'darwin', told
# apart by subsystem (meson >= 1.2) — macos, ios, ios-simulator. Other systems
# have no subsystem of their own, and the method raises when one is not set, so
# the system name stands in for it.
system = target_machine.system()
subsystem = system == 'darwin' ? target_machine.subsystem() : system

# A target this project cannot produce a module for still configures and
# installs cleanly — meson is invoked for the whole build-native matrix, and
# "nothing to build here" must not read as a failure.
_family = target_machine.cpu_family()
# libgav1 prebuilts exist for linux x64, darwin-macos arm64, android arm64 and
# ohos arm64; other targets link nothing.
supported = (system == 'linux' and _family == 'x86_64') \
    or (system == 'darwin' and subsystem == 'macos' and _family == 'aarch64') \
    or (system == 'android' and _family == 'aarch64') \
    or (system == 'ohos' and _family == 'aarch64')
if not supported
    message('@0@: nothing to build for @1@/@2@'.format(meson.project_name(), system, _family))
    subdir_done()
endif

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

if is_macos or is_ios
    add_languages('objcpp')
endif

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

sources = [
    # Interop
    interop_src / 'common-interop.cpp',
    interop_src / 'callback-resource.cpp',
    interop_src / 'interop-logging.cpp',
    interop_src / 'types/signatures.cpp',

    # AV1 decoder backend
    src / 'gav1-interop.cc',
    src / 'Av1Decoder.cc',
]

# libgav1 (Apache-2.0) — static, hidden-visibility prebuilt from
# third-party/gav1, consumed through the auto-downloading subproject wrapper
# (ncnn/skia canon). No abseil: the prebuilt is built with
# LIBGAV1_THREADPOOL_USE_STD_MUTEX=1.
gav1_sp = subproject('gav1')
gav1_dep = gav1_sp.get_variable('gav1_dep')

# Header-only converters shared with the core video package (yuv-to-rgba.h).
# Passed as -I below: include_directories() rejects paths outside this
# package root, and the header must not be duplicated between packages.
core_headers = meson.current_source_dir() / '..' / 'video' / 'src' / 'cpp'

include_dirs = [
    src,
    interop_src,
    interop_src / 'types',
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
    interop_src / 'ani/convertors-ani.cpp',
]

# `-fsemantic-interposition` (added to cflags below) keeps the interop's
# PLT symbol interposition intact under LTO: without it clang's LTO binds
# AniExports::getInstance() locally, registrations land in a module-private
# registry, and the first native call fails with LinkerUnresolvedMethodError
# (see Build_System.md).
lto_flags = is_windows ? [] : ['-flto']

cflags = [
    '-DINTEROP_LIBRARY_NAME=VideoCodecGav1NativeModule',
    '-DKOALA_INTEROP_MODULE=VideoCodecGav1NativeModule',
    '-Wno-non-virtual-dtor',
    '-fno-rtti',
    '-fno-unwind-tables',
    '-fno-asynchronous-unwind-tables',
    '-fno-ident',
    '-fvisibility=hidden',
    '-I' + core_headers,
    '-Wall',
    '-Wno-unused-function',
    '-Wno-unused-variable',
    '-Wno-error=attributes',
    '-fsemantic-interposition'
] + lto_flags

cflags_ani = [ '-DKOALA_ANI' ]

# libgav1 + pthreads only. The static lib is linked with hidden visibility
# upstream (LIBGAV1_PUBLIC) and the module itself is -fvisibility=hidden, so
# nothing leaks outside this .so (pure Apache-2.0 vendoring story).
deps = [gav1_dep]
link_with = []
link_whole = []

if is_linux
    platform_prefix = 'lib'
    platform_suffix = 'so'
endif

if is_macos
    platform_prefix = 'lib'
    # TODO: ekorobeinikov (The pnada virtual machine attempts to load native dependencies as .so files)
    platform_suffix = 'so'
endif

if is_ios
    platform_prefix = 'lib'
    # PandaVM loads native modules as .so, so the iOS suffix is .so too.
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
        '-lpthread',
        '-framework', 'CoreFoundation'
    ]
elif is_ios
    ldflags += [
        '-fPIC',
        '-shared',
        '-lpthread',
        # NOTE: install_name uses .so (not platform_suffix) because PandaVM loads modules as .so,
        # and both dyld and PandaVM must resolve to the same file to avoid duplicate loading.
        '-Wl,-install_name,@rpath/' + platform_prefix + library_name + '.so',
        '-framework', 'CoreFoundation',
        '-framework', 'Foundation'
    ]
elif is_windows
    ldflags += [
        '-lwinpthread'
    ]
endif

if is_ohos
    ldflags = [
        '-lhilog_ndk.z',
        '-luv',
        '-static-libstdc++'
    ]
endif

cflags += platform_defines

shared_library('VideoCodecGav1NativeModule',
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
    link_with: link_with,
    link_whole: link_whole,
    dependencies: deps
)
