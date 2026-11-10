# Copyright (c) 2022-2026 Huawei Device Co., Ltd.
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

project('CvNativeModule', 'c', 'cpp',
    version: '0.1',
    default_options: ['cpp_std=c++17', 'buildtype=release']
)

source_dir = meson.current_source_dir()
src = 'src/cpp'
library_name = 'CvNativeModule'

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
# ncnn prebuilts exist for linux x64, darwin-macos arm64, android arm64, both
# iOS slices and ohos arm64; other targets link nothing.
supported = (system == 'linux' and _family == 'x86_64') \
    or (system == 'darwin' and subsystem == 'macos' and _family == 'aarch64') \
    or (system == 'darwin' and (subsystem == 'ios' or subsystem == 'ios-simulator')) \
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
is_windows = system == 'windows'
is_android = system == 'android'
is_ios = system == 'darwin' and (subsystem == 'ios' or subsystem == 'ios-simulator')
is_ohos = system == 'ohos'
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
if is_macos or is_ios
    add_languages('objcpp')
endif

sources = [
    interop_src / 'common-interop.cpp',
    interop_src / 'callback-resource.cpp',
    interop_src / 'interop-logging.cpp',
    interop_src / 'types/signatures.cpp',

    src / 'cv-interop.cc',
    src / 'CvOps.cc',
    src / 'FrameOpsSession.cc',
    src / 'InferenceSession.cc',
    src / 'ScrfdDetector.cc',
    src / 'ObjectClassifier.cc',
    src / 'GazeDetector.cc',
    src / 'IrisLandmark.cc',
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

sources_ani = [
    interop_src / 'ani/convertors-ani.cpp',
]

# `-fsemantic-interposition` (added to cflags below) keeps the interop's
# PLT symbol interposition intact under LTO: without it clang's LTO binds
# AniExports::getInstance() locally, registrations land in a module-private
# registry, and the first native call fails with LinkerUnresolvedMethodError
# (see Build_System.md).
lto_flags = is_linux ? ['-flto'] : []

cflags = [
    '-DINTEROP_LIBRARY_NAME=CvNativeModule',
    '-DKOALA_INTEROP_MODULE=CvNativeModule',
    '-Wno-non-virtual-dtor',
    '-fno-rtti',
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

deps = []

if is_linux
    platform_prefix = 'lib'
    platform_suffix = 'so'
    ldflags = ['-fPIC', '-shared', '-lpthread', '-lm', '-ldl'] + lto_flags
endif

if is_macos
    platform_prefix = 'lib'
    platform_suffix = 'so'
    ldflags = ['-fPIC', '-shared', '-lpthread', '-framework', 'CoreFoundation']
endif

if is_ios
    platform_prefix = 'lib'
    platform_suffix = 'so'
    ldflags = ['-fPIC', '-shared', '-lpthread', '-Wl,-install_name,@rpath/' + platform_prefix + library_name + '.so', '-framework', 'CoreFoundation']
endif

if is_ohos
    platform_prefix = 'lib'
    platform_suffix = 'so'

    _native_path = run_command('npx', ['oh-tool', 'info', '-p', 'native']).stdout().strip()
    ohos_sdk_include = _native_path / 'sysroot/usr/include'
    include_dirs += [
        interop_src / 'ohos',
    ]
    cflags += [
        '-I' + ohos_sdk_include,
    ]

    ldflags = ['-lhilog_ndk.z', '-lace_ndk.z', '-luv', '-static-libstdc++']
endif

if is_android
    platform_prefix = 'lib'
    platform_suffix = 'so'
    ldflags = ['-fPIC', '-shared', '-llog']
endif

# Swappable on-device inference runtime. `ncnn` links the ncnn static lib from
# a prebuilt archive fetched via subprojects/ncnn (mirrors curl/graphics);
# `none` compiles a stub with no runtime deps.
inference_backend = get_option('inference_backend')
if inference_backend == 'ncnn'
    ncnn_dep = subproject('ncnn').get_variable('ncnn_dep')
    deps += ncnn_dep
    cflags += '-DKOALA_CV_NCNN'
elif inference_backend == 'none'
    cflags += '-DKOALA_CV_NO_RUNTIME'
endif

cflags += platform_defines

shared_library('CvNativeModule',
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
