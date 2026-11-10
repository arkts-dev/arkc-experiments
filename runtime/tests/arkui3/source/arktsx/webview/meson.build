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

project('WebViewNativeModule', 'c', 'cpp',
    version: '0.1',
    default_options: ['cpp_std=c++17', 'buildtype=release']
)

source_dir = meson.current_source_dir()
src = 'src/cpp'
library_name = 'WebViewNativeModule'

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

    src / 'webview-interop.cc',
]

# Per-platform backend, one translation unit under src/cpp/<platform>/.
# Only the matching target compiles its own backend, so the host Linux build
# never sees the Android/OHOS/iOS/macOS sources (which land in later phases).
if is_linux
    sources += [ src / 'linux/webview-linux.cc' ]
endif
if is_android
    sources += [ src / 'android/webview-android.cc' ]
endif
if is_ohos
    sources += [ src / 'ohos/webview-ohos.cc' ]
endif
if is_ios
    sources += [ src / 'ios/webview-ios.mm' ]
endif
if is_macos
    sources += [ src / 'macos/webview-macos.mm' ]
endif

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
    '-DINTEROP_LIBRARY_NAME=WebViewNativeModule',
    '-DKOALA_INTEROP_MODULE=WebViewNativeModule',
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
    # Linux uses headless Chromium over CDP (lib/chromium.ets); the native Linux
    # backend is a stub (webview-linux.cc), so no WebKitGTK dependency.
endif

if is_macos
    platform_prefix = 'lib'
    # TODO: ekorobeinikov (The panda virtual machine attempts to load native dependencies as .so files)
    platform_suffix = 'so'
    ldflags = ['-fPIC', '-shared', '-lpthread', '-framework', 'CoreFoundation', '-framework', 'WebKit']
endif

if is_ios
    platform_prefix = 'lib'
    # PandaVM loads native modules as .so, so the iOS suffix is .so too.
    platform_suffix = 'so'
    # WKWebView backend: WebKit (WKWebView), UIKit (UIView/UIWindow host overlay),
    # Foundation (NSString/NSURL/NSJSONSerialization), -lobjc (ObjC runtime).
    ldflags = ['-fPIC', '-shared', '-lpthread', '-Wl,-install_name,@rpath/' + platform_prefix + library_name + '.so', '-framework', 'CoreFoundation', '-framework', 'WebKit', '-framework', 'UIKit', '-framework', 'Foundation', '-lobjc']
endif

if is_ohos
    platform_prefix = 'lib'
    platform_suffix = 'so'

    # ArkWeb (`-lohweb`) is deliberately NOT linked: the OHOS backend
    # (src/cpp/ohos/webview-ohos.cc) is a thin stub — ArkWeb's `Web` component
    # cannot be instantiated natively nor share a surface with the XComponent,
    # so the browser is the host ArkTS `Web` component instead. When the native
    # OH_ArkWeb_* JS bridge lands, add `-lohweb` here alongside the existing
    # hilog/ace NDK flags.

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
    # -llog: __android_log_print; -landroid: android/log.h conveniences;
    # -static-libstdc++: match the graphics module and avoid a libc++_shared.so
    # runtime dependency for the ANI-loaded module.
    ldflags = ['-fPIC', '-shared', '-landroid', '-llog', '-static-libstdc++']
endif

cflags += platform_defines

shared_library('WebViewNativeModule',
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
    objcpp_args: cflags + cflags_ani,
    link_args: ldflags,
    dependencies: deps
)
