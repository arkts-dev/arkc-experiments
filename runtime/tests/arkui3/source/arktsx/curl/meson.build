# Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

project('CurlNativeModule', 'c', 'cpp',
    version: '0.1',
    default_options: ['cpp_std=c++17', 'buildtype=release']
)

library_name = 'CurlNativeModule'

source_dir = meson.current_source_dir()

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
# curl-bin prebuilts exist for linux (x64/arm64), darwin-macos arm64, both iOS
# slices, android arm64, ohos arm64 and windows x64; other targets link nothing.
supported = (system == 'linux') \
    or (system == 'darwin' and subsystem == 'macos' and _family == 'aarch64') \
    or (system == 'darwin' and (subsystem == 'ios' or subsystem == 'ios-simulator')) \
    or (system == 'android' and _family == 'aarch64') \
    or (system == 'ohos' and _family == 'aarch64') \
    or (system == 'windows' and _family == 'x86_64')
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
is_android = system == 'android'
is_ios = system == 'darwin' and (subsystem == 'ios' or subsystem == 'ios-simulator')
is_windows = system == 'windows'
is_ohos = system == 'ohos'
is_desktop = is_linux or is_macos or is_windows

if is_macos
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

    # Curl implementations
    src / 'curl-interop.cc',
    src / 'CurlEasy.cc',
    src / 'CurlMsg.cc',
    src / 'CurlMulti.cc',
    src / 'CurlShare.cc',
    src / 'Constants.cc',
]

include_dirs = [
    src,
    interop_src,
    interop_src / 'types',
]

if is_ohos
    include_dirs += interop_src / 'ohos'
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
    '-ffunction-sections',
    '-fdata-sections',
    '-DINTEROP_LIBRARY_NAME=' + library_name,
    '-DKOALA_INTEROP_MODULE=' + library_name,
    '-Wno-non-virtual-dtor',
    '-fno-rtti',
    '-fno-exceptions',
    '-fno-unwind-tables',
    '-fno-asynchronous-unwind-tables',
    '-fno-ident',
    '-Wall',
    '-Wno-unused-function',
    '-Wno-unused-variable',
    '-Wno-error=attributes',
    '-fsemantic-interposition'
] + lto_flags

cflags_ani = [ '-DKOALA_ANI' ]

# Dependency on libcurl
# Use prebuilt curl for all platforms
curl_dep = subproject('curl-bin').get_variable('curl_dep')
deps = [curl_dep]

if is_linux or is_android
    platform_prefix = 'lib'
    platform_suffix = 'so'
endif

if is_macos
    platform_prefix = 'lib'
    # TODO: ekorobeinikov (The panda virtual machine attempts to load native dependencies as .so files)
    platform_suffix = 'so'
endif

if is_ios
    platform_prefix = 'lib'
    # PandaVM loads native modules as .so, so the iOS suffix is .so too.
    platform_suffix = 'so'
endif

if is_android
    platform_prefix = 'lib'
    platform_suffix = 'so'
endif

if is_windows
    cflags += ['-DCURL_STATICLIB', '-fomit-frame-pointer', '-march=x86-64', '-mtune=generic']
    platform_prefix = 'lib'
    platform_suffix = 'dll'
endif

if is_ohos
    platform_prefix = 'lib'
    platform_suffix = 'so'
endif


# Set linker options
ldflags = [
    '-fPIC',
    '-shared',
    '-s',
] + lto_flags

if not is_macos and not is_ios
    ldflags += '-Wl,--gc-sections'
endif

if is_ios
    ldflags += [
        # NOTE: install_name uses .so (not platform_suffix) because PandaVM loads modules as .so,
        # and both dyld and PandaVM must resolve to the same file to avoid duplicate loading.
        '-Wl,-install_name,@rpath/' + platform_prefix + library_name + '.so',
        '-Wl,-rpath,@loader_path'
    ]
endif

if not is_android
    ldflags += '-lpthread'
endif

if not is_android
    ldflags += ['-lpthread']
endif

if is_linux
    ldflags += ['-ldl']
endif

if is_windows
    ldflags += ['-Wl,--strip-all', '-lws2_32', '-lwinmm', '-ladvapi32', '-lcrypt32']
endif

if is_ohos
    ldflags += ['-lhilog_ndk.z']
endif

cflags += platform_defines

shared_library(library_name,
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
