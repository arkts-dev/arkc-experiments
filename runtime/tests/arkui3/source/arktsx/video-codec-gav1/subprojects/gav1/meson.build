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

project('gav1', 'cpp',
    version: 'v0.20.0',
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

gav1_dir = get_option('gav1_dir')
if gav1_dir == ''
    gav1_version = get_option('version')
    if gav1_version == ''
        gav1_version = meson.project_version()
    endif

    gav1_dir = 'prebuilt' / gav1_version / buildtype

    if not fs.is_dir(gav1_dir / 'include')
        run_command('node', 'get_prebuilt.mjs',
            '--version=' + gav1_version,
            '--target=' + os,
            '--machine=' + arch,
            '--build-type=' + get_option('build_type'),
            capture: true, check: true)
    endif
else
    if meson.is_subproject() and not fs.is_absolute(gav1_dir)
        # Set path relative to source root
        gav1_dir = '..' / '..' / gav1_dir
    endif
endif

# find_library needs an absolute dir, but include_directories must stay relative
# (meson rejects absolute paths into the source tree, and the downloaded prebuilt
# lives under this subproject). Mirror skia/curl-bin/ncnn: relative paths for
# include_directories, absolute only for find_library(dirs:).
gav1_lib_dir = fs.is_absolute(gav1_dir) ? gav1_dir / 'lib' : meson.current_source_dir() / gav1_dir / 'lib'
gav1_include_dirs = include_directories(
    gav1_dir / 'include',
)

message('Using libgav1 from ' + gav1_dir)

cxx = meson.get_compiler('cpp')
gav1_lib = cxx.find_library('gav1', dirs: gav1_lib_dir, required: true, static: true)

# The prebuilt uses std::mutex threading (LIBGAV1_THREADPOOL_USE_STD_MUTEX=1),
# so the only runtime dependency is pthreads — no abseil libs to link.
thread_dep = dependency('threads')

gav1_dep = declare_dependency(
    include_directories: gav1_include_dirs,
    dependencies: [gav1_lib, thread_dep],
)

summary({
    'gav1 root': gav1_dir,
    'gav1 lib': gav1_lib_dir,
    'Build type': buildtype,
})
