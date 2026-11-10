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

project('filament', 'cpp',
    version: 'v1.76.1',
    default_options: ['cpp_std=c++20'])

oses = { 'emscripten': 'wasm', 'darwin': 'macos' }  # rename meson default names to convenient ones
archs = { 'x86_64': 'x64', 'armv8a': 'arm64', 'aarch64': 'arm64', 'wasm32': 'wasm' }

os = target_machine.system()
os = oses.get(os, os)
arch = target_machine.cpu()
arch = archs.get(arch, arch)

is_ios = os == 'ios'
if is_ios and get_option('ios_device') == 'iphonesimulator'
    os = 'iosSim'
endif

buildtype = '@0@-@1@-@2@'.format(get_option('build_type'), os, arch)
if os == 'ohos'
    buildtype += '-musl'
endif
# The EGL variant is a separate prebuilt tree (third-party/filament/build.sh
# GL_PLATFORM=egl), not a replacement: the default tree keeps the platform's
# historical GL platform (GLX on Linux), and a consumer that must run without an
# X server links the EGL one instead.
#
# Read as an option because meson caches subproject options in the build
# directory: a parent's default_options only apply the first time that directory
# is configured, so a consumer that switches variant on an existing directory
# must set this one too. The parent checks the value below rather than trusting
# it — a mismatch would silently link the wrong prebuilt.
filament_variant = get_option('variant')

fs = import('fs')

filament_dir = get_option('filament_dir')
if filament_dir == ''
    filament_version = get_option('version')
    if filament_version == ''
        filament_version = meson.project_version()
    endif

    if filament_variant != 'default'
        buildtype += '-' + filament_variant
    endif
    filament_dir = 'prebuilt' / filament_version / buildtype

    if not fs.is_dir(filament_dir / 'include')
        run_command('node', 'get_prebuilt.mjs',
            '--version=' + filament_version,
            '--target=' + os,
            '--machine=' + arch,
            '--build-type=' + get_option('build_type'),
            '--variant=' + filament_variant,
            capture: true, check: true)
    endif
else
    if meson.is_subproject() and not fs.is_absolute(filament_dir)
        # Set path relative to source root
        filament_dir = '..' / '..' / filament_dir
    endif
endif

# find_library needs an absolute dir, but include_directories must stay relative
# (meson rejects absolute paths into the source tree, and the downloaded prebuilt
# lives under this subproject). Mirror skia/ncnn: relative paths for
# include_directories, absolute only for find_library(dirs:).
filament_lib_dir = fs.is_absolute(filament_dir) ? filament_dir / 'lib' : meson.current_source_dir() / filament_dir / 'lib'
# Filament installs headers into include/<subdir> (filament/, gltfio/, utils/,
# math/, geometry/, image/, camutils/, ibl/, ktxreader/, filameshio/). Expose the
# single `include` root; all public headers are reachable via their subdir.
filament_include_dirs = include_directories(
    filament_dir / 'include',
)

message('Using Filament from ' + filament_dir)

cxx = meson.get_compiler('cpp')

# Core libraries the scene backend links against. These are always produced by
# the OpenGL host build and installed into lib/. Order is dependency-first
# (most-dependent first) so the static link group resolves interdependencies.
#
# Notes (verified against Filament v1.76.1 CMake):
#   * `math` is header-only (src/dummy.cpp placeholder) and is NOT installed.
#   * `geometry` is a combine_static_libs of geometry + meshoptimizer + mikktspace,
#     so those two are folded in and must NOT be listed separately.
#   * `backend` is raw and links `bluegl` PRIVATE on desktop — both are needed.
core_libnames = [
    'filament',      # engine, scene, renderer, view, material, textures
    'gltfio_core',   # glTF loading
    'uberarchive',   # compiled default (uber) material bundle
    'uberzlib',      # uberarchive parsing (gltfio UbershaderProvider at runtime)
    'backend',       # OpenGL backend
    'bluegl',        # OpenGL loader (host desktop; backend links it PRIVATE)
    'utils',
    'geometry',      # folds meshoptimizer + mikktspace
    'image',
    'camutils',      # camera manipulators
    'ibl',           # image-based lighting
    'ktxreader',     # KTX texture loading
    'filameshio',    # mesh I/O
    'filaflat',      # material flatbuffer reader (filament links it PUBLIC)
    'filabridge',    # material bridge (filament links it PUBLIC)
]

# Support libraries from Filament's vendored third_party/, installed separately
# and needed for the glTF/image path (draco mesh compression, KTX2/basis
# textures, stb image loading, zstd). Header-only deps (robin-map, cgltf, jsmn)
# produce no .a and are skipped automatically. Verified against the first
# ./build.sh install output: `nm -u` on the core archives shows undefined
# stbi_* (-> stb) and ZSTD_* (-> zstd) refs, and no zlib refs — zlib/libpng are
# only used by the offline tools (matc/cmgen), whose archives we do not link.
support_libnames = [
    'dracodec',          # draco mesh decompression (gltfio)
    'basis_transcoder',  # KTX2 / basis texture decoding
    'stb',               # stb_image (gltfio_core references stbi_*)
    'zstd',              # filament + gltfio_core reference ZSTD_*
]

filament_deps = []
foreach libname : core_libnames
    filament_deps += cxx.find_library(libname, dirs: filament_lib_dir, required: true, static: true)
endforeach
foreach libname : support_libnames
    lib = cxx.find_library(libname, dirs: filament_lib_dir, required: false, static: true)
    if lib.found()
        filament_deps += lib
    endif
endforeach

# Filament pulls in the C++ threads library (std::thread in utils/backend).
filament_deps += dependency('threads')

filament_dep = declare_dependency(
    include_directories: filament_include_dirs,
    dependencies: filament_deps,
)

summary({
    'Filament root': filament_dir,
    'Filament lib': filament_lib_dir,
    'Build type': buildtype,
    'GL platform': filament_variant == 'egl' ? 'EGL (headless, no X server)' : 'platform default',
})
