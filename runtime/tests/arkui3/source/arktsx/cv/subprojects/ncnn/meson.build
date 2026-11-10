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

project('ncnn', 'cpp',
    version: 'c189d88-r2',
    default_options: ['cpp_std=c++17'])

# Prebuilt directory naming for the systems meson spells differently.
oses = { 'emscripten': 'wasm' }
archs = { 'x86_64': 'x64', 'armv8a': 'arm64', 'aarch64': 'arm64', 'wasm32': 'wasm' }

# meson has no 'macos' or 'ios' system: Apple targets are all 'darwin' and the
# subsystem says which one (meson >= 1.2). Other systems have no subsystem of
# their own, so the system name stands in for it.
system = target_machine.system()
subsystem = system == 'darwin' ? target_machine.subsystem() : system
os = system == 'darwin' ? subsystem : oses.get(system, system)

arch = target_machine.cpu()
arch = archs.get(arch, arch)

if subsystem == 'ios-simulator'
    os = 'iosSim'
endif

buildtype = '@0@-@1@-@2@'.format(get_option('build_type'), os, arch)
if os == 'ohos'
    buildtype += '-musl'
endif

fs = import('fs')

ncnn_dir = get_option('ncnn_dir')
if ncnn_dir == ''
    ncnn_version = get_option('version')
    if ncnn_version == ''
        ncnn_version = meson.project_version()
    endif

    ncnn_dir = 'prebuilt' / ncnn_version / buildtype

    if not fs.is_dir(ncnn_dir / 'include')
        run_command('node', 'get_prebuilt.mjs',
            '--version=' + ncnn_version,
            '--target=' + os,
            '--machine=' + arch,
            '--build-type=' + get_option('build_type'),
            capture: true, check: true)
    endif
else
    if meson.is_subproject() and not fs.is_absolute(ncnn_dir)
        # Set path relative to source root
        ncnn_dir = '..' / '..' / ncnn_dir
    endif
endif

# find_library needs an absolute dir, but include_directories must stay relative
# (meson rejects absolute paths into the source tree, and the downloaded prebuilt
# lives under this subproject). Mirror skia/curl-bin: relative paths for
# include_directories, absolute only for find_library(dirs:).
ncnn_lib_dir = fs.is_absolute(ncnn_dir) ? ncnn_dir / 'lib' : meson.current_source_dir() / ncnn_dir / 'lib'
# ncnn installs public headers under include/ncnn (e.g. net.h, mat.h) plus the
# generated platform.h / layer_type_enum.h / ncnn_export.h from the build dir.
# Expose both include/ncnn (for `#include "net.h"`) and include (for
# `#include "ncnn/net.h"`).
ncnn_include_dirs = include_directories(
    ncnn_dir / 'include' / 'ncnn',
    ncnn_dir / 'include',
)

message('Using ncnn from ' + ncnn_dir)

cxx = meson.get_compiler('cpp')
ncnn_lib = cxx.find_library('ncnn', dirs: ncnn_lib_dir, required: true, static: true)

# ncnn still uses pthread for NCNN_THREADS (default ON).
thread_dep = dependency('threads')

ncnn_deps = [ncnn_lib, thread_dep]

# Vulkan-enabled prebuilts ship the vendored glslang static libs and libncnn.a
# has undefined glslang symbols in that case. The glslang libs have interdependent
# symbols, so link them as one --start-group block. CPU-only prebuilts ship no
# libglslang.a and need none of this.
glslang_libnames = [
    'glslang',
    'SPIRV',
    'MachineIndependent',
    'GenericCodeGen',
    'OSDependent',
    'glslang-default-resource-limits',
]
if fs.exists(ncnn_lib_dir / 'libglslang.a')
    # Pass the glslang statics as find_library deps instead of a raw
    # -Wl,--start-group block: meson already wraps a shared target's static
    # deps in its own link group, and a nested group is a hard error for lld
    # (Android NDK). The glslang libs have interdependent symbols, which the
    # single meson-emitted group resolves.
    foreach libname : glslang_libnames
        ncnn_deps += cxx.find_library(libname, dirs: ncnn_lib_dir, required: true, static: true)
    endforeach
endif

ncnn_dep = declare_dependency(
    include_directories: ncnn_include_dirs,
    dependencies: ncnn_deps,
    compile_args: ['-DNCNN_STATIC_DEFINE'],
)

summary({
    'ncnn root': ncnn_dir,
    'ncnn lib': ncnn_lib_dir,
    'Build type': buildtype,
})
