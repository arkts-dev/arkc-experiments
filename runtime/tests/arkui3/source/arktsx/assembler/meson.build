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

project('AssemblerNativeModule', 'cpp',
    version: '0.1',
    default_options: ['cpp_std=c++17', 'buildtype=release']
)

source_dir = meson.current_source_dir()
library_name = 'AssemblerNativeModule'

fs = import('fs')
cpp = meson.get_compiler('cpp')

os = target_machine.system()

is_linux = os == 'linux'

# The assembler prebuilt (Release-linux-x64) is Linux-only; there is no macOS
# build of libarkassembler in third-party/assembler yet. Every other target
# configures cleanly and installs nothing rather than failing the matrix.
if not (is_linux and target_machine.cpu_family() == 'x86_64')
    message('@0@: nothing to build for @1@/@2@'.format(
        meson.project_name(), os, target_machine.cpu_family()))
    subdir_done()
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

# The assembler prebuilt (see third-party/assembler). Bump the version token in
# lockstep with third-party/assembler/checkout.sh (RUNTIME_CORE_COMMIT).
# Relative to the package source dir, mirroring the sqlite module's third_party path.
assembler_rel = '../../third-party/assembler/prebuilt/a034e743/Release-linux-x64'

arkc_source = get_option('arkc_source')
arkc_build = get_option('arkc_build')
if (arkc_source == '') != (arkc_build == '')
    error('arkc_source and arkc_build must be supplied together')
endif
if arkc_build == '' and not fs.is_dir(assembler_rel / 'lib')
    error('assembler prebuilt not found at ' + assembler_rel + '; supply arkc_source/arkc_build or fetch the standalone assembler prebuilt')
endif

sources = [
    # Interop
    interop_src / 'common-interop.cpp',
    interop_src / 'callback-resource.cpp',
    interop_src / 'interop-logging.cpp',
    interop_src / 'types/signatures.cpp',

    # Assembler native implementations
    src / 'assembler-interop.cc',
    src / 'Assembler.cc',
    src / 'ProgramBuilder.cc',
]

include_dirs = [
    src,
    interop_src,
    interop_src / 'types',

]
if arkc_build != ''
    include_dirs += [
        arkc_source / 'runtime',
        arkc_source / 'runtime/assembler',
        arkc_source / 'runtime/plugins/ets/assembler/extension',
        arkc_source / 'runtime/third_party/utils_native/base/include',
        arkc_build,
        arkc_build / 'assembler',
        arkc_build / 'libarkbase/panda_gen_options',
    ]
else
    include_dirs += [
        assembler_rel / 'include',
        assembler_rel / 'include/assembler',
        assembler_rel / 'include/assembler-gen',
        assembler_rel / 'include/utils_native',
    ]
endif

include_dirs_ani = [
    interop_src / 'ani',
    interop_src / 'ani/panda'
]

sources_ani = [
    interop_src / 'ani/convertors-ani.cpp'
]

cflags = [
    '-DINTEROP_LIBRARY_NAME=AssemblerNativeModule',
    '-DKOALA_INTEROP_MODULE=AssemblerNativeModule',
    '-DPANDA_TARGET_UNIX',
    '-DPANDA_TARGET_AMD64',
    '-DPANDA_TARGET_LINUX',
    '-Wno-non-virtual-dtor',
    '-fno-rtti',
    '-fno-unwind-tables',
    '-fno-asynchronous-unwind-tables',
    '-fno-ident',
    '-Wall',
    '-Wno-unused-function',
    '-Wno-unused-variable',
    '-Wno-error=attributes'
]

cflags_ani = [ '-DKOALA_ANI' ]

ldflags = []

platform_prefix = 'lib'
platform_suffix = 'so'
ldflags += ['-fPIC', '-shared', '-lpthread', '-lm', '-ldl']
cflags += platform_defines

# Link against the assembler prebuilt and its runtime deps. find_library needs
# an absolute dir, unlike include_directories which wants the relative form.
assembler_abs = arkc_build != '' ? arkc_build : source_dir / assembler_rel
assembler_deps = [
    cpp.find_library('arkassembler', dirs: assembler_abs / 'lib', required: true),
    cpp.find_library('arkfile', dirs: assembler_abs / 'lib', required: true),
    cpp.find_library('arkbase', dirs: assembler_abs / 'lib', required: true),
    cpp.find_library('arkziparchive', dirs: assembler_abs / 'lib', required: true),
    cpp.find_library('c_secshared', dirs: assembler_abs / 'lib', required: true),
]

shared_library(library_name,
    sources + sources_ani,
    override_options: [
        'b_lundef=false',
    ],
    install: true,
    name_prefix: platform_prefix,
    name_suffix: platform_suffix,
    include_directories: include_dirs + include_dirs_ani,
    # Install at the prefix root: build-native.mjs passes prebuilts/<target>.
    install_dir: '',
    cpp_args: cflags + cflags_ani,
    link_args: ldflags,
    dependencies: assembler_deps
)
