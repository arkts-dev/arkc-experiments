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

project('CompressNativeModule', 'c', 'cpp',
    version: '0.1',
    default_options: ['cpp_std=c++17', 'buildtype=release']
)

library_name = 'CompressNativeModule'

source_dir = meson.current_source_dir()

archs = { 'x86_64': 'x64', 'aarch64': 'arm64', 'armv7-a': 'arm32', 'wasm32': 'wasm' }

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

    # Compress implementations
    src / 'compress-interop.cc',
    src / 'Compress.cc',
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
]

cflags_ani = [ '-DKOALA_ANI' ]

deps = []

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


ldflags = []

if is_linux
    ldflags += [
        '-fPIC',
        '-shared',
        '-lpthread',
        '-ldl',
        '-lz'
    ]
elif is_macos
    ldflags += [
        '-fPIC',
        '-shared',
        '-lpthread',
        '-lz'
    ]
elif is_ios
    ldflags += [
        '-fPIC',
        '-shared',
        '-lpthread',
        '-lz',
        # NOTE: install_name uses .so (not platform_suffix) because PandaVM loads modules as .so,
        # and both dyld and PandaVM must resolve to the same file to avoid duplicate loading.
        '-Wl,-install_name,@rpath/' + platform_prefix + library_name + '.so',
        '-Wl,-rpath,@loader_path'
    ]
elif is_windows
    # TODO: Windows zlib is not bundled; link a MinGW zlib (zlib1) when available.
    ldflags += [
        '-lwinpthread',
        '-lz'
    ]
endif

if is_ohos
    ldflags = [
        '-lhilog_ndk.z',
        '-lace_ndk.z',
        '-lace_napi.z',
        '-luv',
        '-lz',
        '-static-libstdc++'
    ]
endif

if is_android
    ldflags += ['-lz']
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
