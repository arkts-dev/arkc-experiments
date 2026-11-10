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

project('SceneNativeModule', 'c', 'cpp',
    version: '0.1',
    default_options: ['cpp_std=c++20', 'buildtype=release']
)

source_dir = meson.current_source_dir()
src = 'src/cpp'
library_name = 'SceneNativeModule'

fs = import('fs')

os = target_machine.system()

# Filament's prebuilts cover Linux x64 (GLX by default, EGL-headless under
# -D gl_platform=egl) and OHOS arm64 (EGL-headless). Any other target configures
# cleanly and installs nothing — meson is invoked for the whole build-native
# matrix, and a target this project has no prebuilt for must not fail the run.
is_ohos = os == 'ohos'
if not ((os == 'linux' and target_machine.cpu_family() == 'x86_64')
        or (is_ohos and target_machine.cpu_family() == 'aarch64'))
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

# Which Filament prebuilt the module links, and with it which window-system
# libraries it needs. `default` follows the platform (GLX on Linux, EGL on
# OHOS); `egl` selects the EGL-headless prebuilt, so a Linux module reaches GL
# through EGL alone and renders on a host with no X server at all — a GPU box
# without a monitor (EGL device platform) or a container without one (EGL
# surfaceless + Mesa llvmpipe). Build it with
# `npm run compile:native:linux-x64:egl`; the desktop default is untouched.
gl_platform = get_option('gl_platform')
if gl_platform == 'egl' and is_ohos
    error('gl_platform=egl is a Linux variant; the OHOS prebuilt is EGL already.')
endif
use_egl = gl_platform == 'egl'

sources = [
    interop_src / 'common-interop.cpp',
    interop_src / 'callback-resource.cpp',
    interop_src / 'interop-logging.cpp',
    interop_src / 'types/signatures.cpp',

    src / 'scene-interop.cc',
    src / 'Scene.cc',
    src / 'filament-backend.cc',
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

# interop-logging.h pulls in the hilog-backed oh_log.h shim under KOALA_OHOS.
include_dirs_ohos = [
    interop_src / 'ohos',
]

sources_ani = [
    interop_src / 'ani/convertors-ani.cpp',
]

# Filament is compiled with clang + libc++; our own translation units must use
# the same toolchain/ABI or std::string/container state corrupts at the
# boundary. See third-party/filament/README.md.
# On OHOS the NDK clang++ already defaults to libc++ and links against musl,
# so no -stdlib flag is needed there.
cflags = [
    '-DINTEROP_LIBRARY_NAME=SceneNativeModule',
    '-DKOALA_INTEROP_MODULE=SceneNativeModule',
    '-Wno-non-virtual-dtor',
    '-fno-rtti',
    '-fno-ident',
    '-Wall',
    '-Wno-unused-function',
    '-Wno-unused-variable',
    '-Wno-error=attributes',
]
if is_ohos
    cflags += [
        '-D__MUSL__',
    ]
else
    cflags += [
        '-fno-unwind-tables',
        '-fno-asynchronous-unwind-tables',
        '-stdlib=libc++',
    ]
endif
cflags += platform_defines

cflags_ani = [ '-DKOALA_ANI' ]

# Filament prebuilt (static archives + include dirs), consumed via the wrapper
# subproject mirroring skia/ncnn. The variant names the prebuilt tree to link
# (see subprojects/filament/meson.build).
filament_variant = use_egl ? 'egl' : 'default'
filament = subproject('filament', default_options: ['variant=' + filament_variant])
# Meson stores subproject options in the build directory, so default_options
# above only apply when that directory is configured for the first time —
# switching gl_platform on an existing directory needs -D filament:variant=<v>
# as well (build-native.mjs is given both by the package's npm scripts). Check
# rather than trust: silently linking the other prebuilt would look like a
# working build that renders through the wrong GL platform.
if filament.get_variable('filament_variant') != filament_variant
    error('Filament prebuilt variant is "@0@", not "@1@" — the build directory cached an earlier configure. Re-run with -D filament:variant=@1@ (see arktsx/scene/package.json).'
        .format(filament.get_variable('filament_variant'), filament_variant))
endif
filament_dep = filament.get_variable('filament_dep')

cpp = meson.get_compiler('cpp')
deps = [filament_dep, dependency('threads')]
if is_ohos
    # EGL/GLESv3 come as -l flags below; the sysroot has no X11/dl/m stubs to
    # find_library against (musl folds them into libc).
    ldflags = [
        '-fPIC',
        '-shared',
        '-lEGL',
        '-lGLESv3',
        '-lhilog_ndk.z',
        '-static-libstdc++',
    ]
else
    deps += [
        cpp.find_library('dl', required: true),
        cpp.find_library('m', required: true),
    ]
    if use_egl
        # The EGL variant is Filament's GLES path: PlatformEGL creates an OpenGL
        # ES context and the backend calls the GL entry points directly (no bluegl
        # indirection), so the module links EGL *and* the GLES library — the same
        # shape the OHOS build links with -lEGL -lGLESv3.
        deps += [
            cpp.find_library('EGL', required: true),
            cpp.find_library('GLESv2', required: true),
        ]
    else
        # PlatformGLX dlopens libGL/libX11 at runtime; the link is what keeps
        # them in the module's DT_NEEDED set.
        deps += [
            cpp.find_library('GL', required: true),
            cpp.find_library('X11', required: true),
        ]
    endif
    # -stdlib=libc++ must also be passed at link time so the driver links
    # libc++/libc++abi rather than libstdc++.
    ldflags = ['-fPIC', '-shared', '-lpthread', '-stdlib=libc++']
endif

# The default module installs at the prefix root (build-native.mjs passes
# prebuilts/<target>); the EGL variant installs beside it, so both can exist and
# hook/build.yml picks between them by build tag. arktsx/scripts/stage-packages.mjs
# keeps staging the root module into .packages.
scene_install_dir = use_egl ? 'egl' : ''

platform_include_dirs = is_ohos ? include_dirs + include_dirs_ohos + include_dirs_ani : include_dirs + include_dirs_ani

shared_library(library_name,
    sources + sources_ani,
    override_options: [
        'b_lundef=false',
    ],
    install: true,
    name_prefix: 'lib',
    name_suffix: 'so',
    include_directories: platform_include_dirs,
    install_dir: scene_install_dir,
    cpp_args: cflags + cflags_ani,
    link_args: ldflags,
    dependencies: deps
)
