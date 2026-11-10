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

project('DeviceNativeModule', 'c', 'cpp',
    version: '0.1',
    default_options: ['cpp_std=c++17', 'buildtype=release']
)

source_dir = meson.current_source_dir()
src = 'src/cpp'
library_name = 'DeviceNativeModule'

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
is_windows = system == 'windows'
is_android = system == 'android'
is_ios = system == 'darwin' and (subsystem == 'ios' or subsystem == 'ios-simulator')
is_ohos = system == 'ohos'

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

    src / 'device-interop.cc',
    src / 'Battery.cc',
    src / 'Biometric.cc',
    src / 'Connectivity.cc',
    src / 'DeviceInfo.cc',
    src / 'Location.cc',
    src / 'Nfc.cc',
    src / 'Picker.cc',
    src / 'SecureStore.cc',
    src / 'Sensor.cc',
]

# Shared JNI bridge header lives in @arktsx/utils (no native build there,
# header-only consumption) and DeviceBridge events arrive via RegisterNatives.
utils_package = run_command('node', '-p', 'require.resolve("@arktsx/utils/package.json").slice(0, -12)', check: true).stdout().strip()
utils_src = utils_package / 'src/cpp'

android_sources = []

include_dirs = [
    src,
    interop_src,
    interop_src / 'types',
]

if is_android
    include_dirs += [ utils_src ]
    android_sources += [ src / 'android' / 'DeviceJni.cc' ]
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
lto_flags = is_linux ? ['-flto'] : []

cflags = [
    '-DINTEROP_LIBRARY_NAME=DeviceNativeModule',
    '-DKOALA_INTEROP_MODULE=DeviceNativeModule',
    '-Wno-non-virtual-dtor',
    '-fno-rtti',
    '-fno-ident',
    '-Wall',
    '-Wno-unused-function',
    '-Wno-unused-variable',
    '-Wno-error=attributes',
    '-fsemantic-interposition'
] + lto_flags

if not is_windows
    cflags += ['-fno-unwind-tables', '-fno-asynchronous-unwind-tables']
endif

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
    # KOALA_MACOS routes the desktop simulation backends (clipboard, location,
    # device info) and the DEVICE_PLATFORM detection; KOALA_IOS is kept for
    # future iOS-native backends.
    platform_prefix = 'lib'
    # PandaVM loads native modules as .so, so the iOS suffix is .so too.
    platform_suffix = 'so'
    # NOTE: install_name uses .so (not platform_suffix) because PandaVM loads modules as .so,
    # and both dyld and PandaVM must resolve to the same file to avoid duplicate loading.
    ldflags = ['-fPIC', '-shared', '-lpthread', '-Wl,-install_name,@rpath/' + platform_prefix + library_name + '.so', '-Wl,-rpath,@loader_path']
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

    ldflags = [
        '-lhilog_ndk.z',
        '-llocation_ndk',
        '-ldeviceinfo_ndk.z',
        '-lability_access_control',
        '-lohsensor',
        '-lnet_connection',
        '-lohbattery_info',
        '-lhuks_ndk.z',
        '-lnative_window_manager',
        '-static-libstdc++',
    ]
endif

if is_android
    platform_prefix = 'lib'
    platform_suffix = 'so'
    ldflags = ['-fPIC', '-shared', '-landroid', '-llog']
endif

if is_windows
    platform_prefix = 'lib'
    platform_suffix = 'dll'
    ldflags = ['-lwinpthread']
endif

cflags += platform_defines

shared_library('DeviceNativeModule',
    sources + sources_ani + android_sources,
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
