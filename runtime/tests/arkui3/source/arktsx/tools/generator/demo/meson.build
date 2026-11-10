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

project('GeneratorDemoNativeModule', 'c', 'cpp',
    version: '0.1',
    default_options: ['cpp_std=c++17', 'buildtype=release']
)

source_dir = meson.current_source_dir()

archs = { 'x86_64': 'x64', 'aarch64': 'arm64', 'armv7-a': 'arm32', 'wasm32': 'wasm' }

# meson has no 'macos' or 'ios' system: every Apple target is 'darwin', told
# apart by subsystem (meson >= 1.2) — macos, ios, ios-simulator. Other systems
# have no subsystem of their own, and the method raises when one is not set, so
# the system name stands in for it.
system = target_machine.system()
subsystem = system == 'darwin' ? target_machine.subsystem() : system

arch = target_machine.cpu()
arch = archs.get(arch, arch)

is_linux = system == 'linux'
is_macos = system == 'darwin' and subsystem == 'macos'
is_ohos = system == 'ohos'

interop_src = '../../../../node_modules/@koalaui/interop/src/cpp'
src = 'src/cpp'
external_dir = 'external'

sources = [
    interop_src / 'common-interop.cpp',
    interop_src / 'callback-resource.cpp',
    interop_src / 'interop-logging.cpp',
    interop_src / 'types/signatures.cpp',
    src / 'generated/ShowcaseApi.gen.cc',
    src / 'generated/ShowcaseArrayApi.gen.cc',
    src / 'generated/ShapeApi.gen.cc',
    src / 'ani_conv.cc',
    # The external library's C API: extern "C" entry points (named to match the
    # generated IDL symbols) that adapt Pod-typed arguments to the external
    # library's C++ types.  Lives here (not in the external lib target) because
    # it needs access to K-type interop headers and the generated Pod types.
    src / 'showcase_c_api.cc',
    src / 'shape_c_api.cc',
    src / 'demo_native_overrides.cc',
]

# Sources for the external library being wrapped.
# This library has NO dependency on K-types, interop headers, or generated code.
# It is compiled with minimal flags and is completely self-contained.
sources_external = [
    external_dir / 'showcase_lib.cc',
    external_dir / 'shape_lib.cc',
]

sources_ani = [
    interop_src / 'ani/convertors-ani.cpp',
]

include_dirs = [
    src,
    external_dir,
    interop_src,
    interop_src / 'types',
]

include_dirs_ani = [
    interop_src / 'ani',
    interop_src / 'ani/panda',
]

cflags = [
    '-DINTEROP_LIBRARY_NAME=GeneratorDemoNativeModule',
    '-DKOALA_INTEROP_MODULE=GeneratorDemoNativeModule',
    '-Wno-non-virtual-dtor',
    '-fno-rtti',
    '-Wall',
    '-Wno-unused-function',
    '-Wno-unused-variable',
    '-Wno-error=attributes',
]

cflags_ani = [
    '-DKOALA_ANI',
]

deps = []

if is_linux
    cflags += ['-DKOALA_LINUX']
    platform_prefix = 'lib'
    platform_suffix = 'so'
endif

if is_macos
    cflags += ['-DKOALA_MACOS']
    platform_prefix = 'lib'
    platform_suffix = 'dylib'
endif

if is_ohos
    cflags += ['-DKOALA_LINUX']
    platform_prefix = 'lib'
    platform_suffix = 'so'
endif

ldflags = [
    '-fPIC',
    '-shared',
    '-lpthread',
]

if is_ohos
    ldflags = [
        '-lhilog_ndk.z',
        '-lace_ndk.z',
        '-lace_napi.z',
        '-luv',
        '-static-libstdc++',
    ]
endif

demo_external_lib = shared_library('DemoExternalLib',
    sources_external,
    override_options: [
        'b_lundef=false',
    ],
    install: true,
    name_prefix: platform_prefix,
    name_suffix: platform_suffix,
    include_directories: [external_dir],
    install_dir: source_dir / 'build',
    cpp_args: ['-Wall', '-Wno-unused-function', '-Wno-unused-variable'],
    link_args: ldflags,
)

shared_library('GeneratorDemoNativeModule',
    sources + sources_ani,
    override_options: [
        'b_lundef=false',
    ],
    install: true,
    name_prefix: platform_prefix,
    name_suffix: platform_suffix,
    include_directories: include_dirs + include_dirs_ani,
    install_dir: source_dir / 'build',
    cpp_args: cflags + cflags_ani,
    link_args: ldflags,
    link_with: [demo_external_lib],
    dependencies: deps
)
