# Copyright (c) 2025-2026 Huawei Device Co., Ltd.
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

project('GraphicsNativeModule', 'c', 'cpp',
    version: '0.1',
    default_options: ['cpp_std=c++20', 'buildtype=release', 'b_ndebug=true', 'b_lto=true']
)

library_name = 'GraphicsNativeModule'

source_dir = meson.current_source_dir()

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
family = target_machine.cpu_family()

is_linux = system == 'linux'
is_macos = system == 'darwin' and subsystem == 'macos'
is_ios = system == 'darwin' and (subsystem == 'ios' or subsystem == 'ios-simulator')
is_windows = system == 'windows'
is_ohos = system == 'ohos'
is_android = system == 'android'
is_desktop = is_linux or is_macos or is_windows

# The skia/ncnn prebuilts this module links cover linux x64, darwin-macos arm64,
# windows x64, android arm64, both iOS slices and ohos arm64. Every other target
# configures cleanly and installs nothing: build-native.mjs invokes meson for
# the whole target matrix, and a target with no prebuilt must not fail the run.
if not (is_ios
        or (is_linux and family == 'x86_64')
        or (is_macos and family == 'aarch64')
        or (is_windows and family == 'x86_64')
        or (is_android and family == 'aarch64')
        or (is_ohos and family == 'aarch64'))
    message('@0@: nothing to build for @1@/@2@'.format(meson.project_name(), system, family))
    subdir_done()
endif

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
third_party = '../../third-party'

python = import('python').find_installation()

# Variants built in one configure. The default module is installed at the
# prefix root; each extra variant lands in its own subdirectory, and the hook
# file picks between them with mutually exclusive tags:
#   desktop         — normal + headless (the MCP renderer needs the latter)
#   ohos            — skia (default) + rosen
#   android         — skia (default) + android-graphics
#   everything else — the single default module
variant_specs = []
if is_ohos
    variant_specs = [
        { 'backend': 'skia', 'dir': '', 'headless': false },
        { 'backend': 'rosen', 'dir': 'rosen', 'headless': false },
    ]
elif is_android
    variant_specs = [
        { 'backend': 'skia', 'dir': '', 'headless': false },
        { 'backend': 'android-graphics', 'dir': 'android-graphics', 'headless': false },
    ]
elif is_desktop
    variant_specs = [
        { 'backend': 'skia', 'dir': '', 'headless': false },
        { 'backend': 'skia', 'dir': 'headless', 'headless': true },
    ]
else
    variant_specs = [
        { 'backend': 'skia', 'dir': '', 'headless': false },
    ]
endif

# Shared sources (platform-agnostic), reused by every variant.
shared_sources = [
    src / 'Managed.cc',
    src / 'NativeRenderer.cc',
    src / 'PandaVMLoader.cc',
    src / 'Platform.cc',
    src / 'StdVectorDecoder.cc',
    src / 'type-registry.cc',
    src / 'a11y/AccessibilityTreeHost.cc',
]

interop_sources = [
    interop_src / 'common-interop.cpp',
    interop_src / 'callback-resource.cpp',
    interop_src / 'interop-logging.cpp',
    interop_src / 'types/signatures.cpp',
]

sources_ani = [
    interop_src / 'ani/convertors-ani.cpp',
]

include_dirs_ani = [
    interop_src / 'ani',
    interop_src / 'ani' / 'panda'
]

include_dirs_glfw = [
    src / 'glfw',
    # Xrandr stub (see src/cpp/glfw/stubs/X11/extensions/Xrandr.h): provides
    # the RROutput/RRCrtc typedefs glfw3native.h needs, so the build doesn't
    # require libxrandr-dev. Searched before the system X11 headers.
    src / 'glfw' / 'stubs',
]

include_dirs_ohos = [
    interop_src / 'ohos',
    src / 'ohos'
]

# The android-graphics bridge is a self-contained source set: it replaces the
# shared+backend sources rather than adding to them.
android_graphics_sources = [
    interop_src / 'common-interop.cpp',
    interop_src / 'callback-resource.cpp',
    interop_src / 'interop-logging.cpp',
    interop_src / 'types/signatures.cpp',

    # Android-specific infrastructure
    src / 'android/frame.cc',
    src / 'android/graphics-interop.cc',
    src / 'android/platform-api.cc',
    src / 'android/android-redrawer.cc',
    src / 'android/android-redrawer-data.cc',

    src / 'headless/headless.cc',
    src / 'type-registry.cc',
    src / 'PandaVMLoader.cc',
    src / 'android/engine.cc',
    # Android Graphics JNI Bridges
    src / 'android/bridges.cc',
    src / 'android/Canvas.cc',
    src / 'android/Paint.cc',
    src / 'android/Path.cc',
    src / 'android/Bitmap.cc',
    src / 'android/Region.cc',
    src / 'android/Matrix.cc',
    src / 'android/Surface.cc',
    src / 'android/PictureRecorder.cc',
    src / 'android/Drawable.cc',
    src / 'android/Data.cc',
    src / 'android/Typeface.cc',
    src / 'android/FontMgr.cc',
    src / 'android/Paragraph.cc',
    src / 'android/ColorFilter.cc',
    # New stub files
    src / 'android/BackendRenderTarget.cc',
    src / 'android/Blender.cc',
    src / 'android/Codec.cc',
    src / 'android/ColorSpace.cc',
    src / 'android/DirectContext.cc',
    src / 'android/Font.cc',
    src / 'android/FontStyleSet.cc',
    src / 'android/FrameInfo.cc',
    src / 'android/ImageFilter.cc',
    src / 'android/ImageGenerator.cc',
    src / 'android/MaskFilter.cc',
    src / 'android/NativeRenderer.cc',
    src / 'android/PathEffect.cc',
    src / 'android/PathMeasure.cc',
    src / 'android/PathSegmentIterator.cc',
    src / 'android/PixelRef.cc',
    src / 'android/Pixmap.cc',
    src / 'android/RecordingContext.cc',
    src / 'android/RuntimeEffect.cc',
    src / 'android/RuntimeShaderBuilder.cc',
    src / 'android/Shader.cc',
    src / 'android/TextBlob.cc',
    src / 'android/TextBlobIter.cc',
    src / 'android/TextBlobBuilder.cc',
    src / 'android/TexturedImage.cc',
    src / 'android/Extension.cc',
    src / 'android/PlatformOS.cc',
    src / 'android/svg/SVGDOM.cc',
    src / 'android/svg/SVGNode.cc',
    src / 'android/svg/SVGSVG.cc',
]

foreach variant : variant_specs
    backend = variant['backend']
    variant_dir = variant['dir']
    variant_headless = variant.get('headless', false)
    is_skia = backend == 'skia'
    is_rosen = backend == 'rosen'
    is_android_graphics = backend == 'android-graphics'
    is_glfw = is_desktop and not variant_headless

    # Backend source directory and its common file set.
    if is_android_graphics
        backend_src = src / 'android'
    elif is_rosen
        backend_src = src / 'rosen'
    else
        backend_src = src / 'skia'
    endif

    backend_sources = [
        backend_src / 'BackendRenderTarget.cc',
        backend_src / 'Bitmap.cc',
        backend_src / 'Blender.cc',
        backend_src / 'Canvas.cc',
        backend_src / 'Codec.cc',
        backend_src / 'ColorFilter.cc',
        backend_src / 'ColorSpace.cc',
        backend_src / 'ColorType.cc',
        backend_src / 'Data.cc',
        backend_src / 'DirectContext.cc',
        backend_src / 'Drawable.cc',
        backend_src / 'Font.cc',
        backend_src / 'FontMgr.cc',
        backend_src / 'FontStyleSet.cc',
        backend_src / 'FrameInfo.cc',
        backend_src / 'Image.cc',
        backend_src / 'ImageFilter.cc',
        backend_src / 'ManagedString.cc',
        backend_src / 'MaskFilter.cc',
        backend_src / 'Matrix.cc',
        backend_src / 'Paint.cc',
        backend_src / 'Path.cc',
        backend_src / 'PathEffect.cc',
        backend_src / 'PathMeasure.cc',
        backend_src / 'PathSegmentIterator.cc',
        backend_src / 'Picture.cc',
        backend_src / 'PictureRecorder.cc',
        backend_src / 'PixelRef.cc',
        backend_src / 'Pixmap.cc',
        backend_src / 'Rect.cc',
        backend_src / 'RefCnt.cc',
        backend_src / 'Region.cc',
        backend_src / 'RuntimeEffect.cc',
        backend_src / 'RuntimeShaderBuilder.cc',
        backend_src / 'Shader.cc',
        backend_src / 'ShadowUtils.cc',
        backend_src / 'Surface.cc',
        backend_src / 'TextBlob.cc',
        backend_src / 'TextBlobBuilder.cc',
        backend_src / 'Typeface.cc',
        backend_src / 'capabilities.cc',
        backend_src / 'frame.cc',
        backend_src / 'graphics-interop.cc',
        backend_src / 'platform-api.cc',
    ]

    if is_skia
        backend_sources += [
            backend_src / 'VideoTexture.cc',
            backend_src / 'paragraph/FontCollection.cc',
            backend_src / 'paragraph/LineMetrics.cc',
            backend_src / 'paragraph/ParagraphBuilder.cc',
            backend_src / 'paragraph/ParagraphCache.cc',
            backend_src / 'paragraph/Paragraph.cc',
            backend_src / 'paragraph/ParagraphStyle.cc',
            backend_src / 'paragraph/StrutStyle.cc',
            backend_src / 'paragraph/TextBox.cc',
            backend_src / 'paragraph/TextStyle.cc',
            backend_src / 'paragraph/TypefaceFontProvider.cc',
            backend_src / 'svg/SVGCanvas.cc',
            backend_src / 'svg/SVGDOM.cc',
            backend_src / 'svg/SVGNode.cc',
            backend_src / 'svg/SVGSVG.cc',
            backend_src / 'PdfDocument.cc',
        ]
    elif is_rosen
        backend_sources += [
            backend_src / 'VideoTexture.cc',
            backend_src / 'text/FontCollection.cc',
            backend_src / 'text/LineMetrics.cc',
            backend_src / 'text/Paragraph.cc',
            backend_src / 'text/ParagraphBuilder.cc',
            backend_src / 'text/ParagraphStyle.cc',
            backend_src / 'text/TypefaceFontProvider.cc',
            backend_src / 'text/TextStyle.cc',
            backend_src / 'svg/SVGCanvas.cc',
            backend_src / 'svg/SVGDOM.cc',
            backend_src / 'svg/SVGNode.cc',
            backend_src / 'svg/SVGSVG.cc',
        ]
    endif

    backend_include_dirs = [
        backend_src,
        src,
        third_party / 'nanosvg',
    ]

    deps = []
    if is_skia and not is_android_graphics
        deps += subproject('skia').get_variable('skia_dep')
    endif

    if is_android_graphics
        sources = android_graphics_sources
        include_dirs = [
            src,
            interop_src,
            interop_src / 'types',
            src / 'android',
            third_party / 'nanosvg',
        ]
    else
        sources = interop_sources + shared_sources + backend_sources
        sources += [src / 'headless/headless.cc']
        include_dirs = [
            src,
            interop_src,
            interop_src / 'types',
        ] + backend_include_dirs
    endif

    sources_glfw = []
    if is_glfw
        if is_linux or is_windows
            sources_glfw += [
                src / 'glfw/glfw.cc',
                src / 'glfw/GLNativeRenderer.cc'
            ]
        endif

        if is_macos
            sources_glfw += [
                src / 'glfw/glfw.cc',
                src / 'glfw/glfw-metal.mm'
            ]
        endif
    endif

    cflags = [
        '-DINTEROP_LIBRARY_NAME=' + library_name,
        '-DKOALA_INTEROP_MODULE=' + library_name,
        '-Os',
        '-Wno-non-virtual-dtor',
        '-fno-rtti',
        '-Wall',
        '-Wno-unused-function',
        '-Wno-unused-variable',
        '-Wno-error=attributes',
        # Skia headers use [[clang::reinitializes]]; GCC silently ignores it and warns.
        # Targeted -Wno-attributes=clang::reinitializes needs GCC 12+, so blanket it.
        '-Wno-attributes'
    ]
    ldflags = ['-static-libstdc++']
    cflags_ani = [ '-DKOALA_ANI' ]

    if is_skia and not is_android_graphics
        cflags += ['-DSK_BUILD_FOR_' + os.to_upper()]
    endif

    if is_glfw and is_skia
        deps += subproject('glfw3-bin').get_variable('glfw_dep')
    endif

    if is_linux and is_skia
        deps += dependency('fontconfig')
    endif

    if is_linux
        wayland_dep = dependency('wayland-client', required: false)
        has_wayland = wayland_dep.found() and not variant_headless
        cflags += [
            '-Wno-unused',
            # '-D_GLIBCXX_USE_CXX11_ABI=0' removed for m152 — prebuilt uses new C++ ABI
        ]
        if has_wayland
            cflags += ['-DKOALA_HAS_WAYLAND']
        endif
        if variant_headless
            cflags += ['-DARKUI3_HEADLESS_ONLY']
            # No-op GL stubs: the arm64 Skia prebuilt references EGL/GLES symbols even
            # in headless mode; abort if one is erroneously reached on this path.
            sources += [src / 'headless/stubgl.cc']
        endif
    endif

    if is_windows
        cflags += [
            '-D_CRT_SECURE_NO_WARNINGS',
            '-D_HAS_EXCEPTIONS=0',
            '-DWIN32_LEAN_AND_MEAN',
            '-DNOMINMAX',
            '-DSK_GAMMA_APPLY_TO_A8'
        ]
    endif

    clang_flags = [
        '-std=c++20',
        '-Wno-non-virtual-dtor',
        '-fno-rtti',
        '-Wall',
        '-Wno-unused-function',
        '-Wno-unused-variable',
        '-Wno-error=attributes',
        '-Wno-attributes',
        '-Wno-macro-redefined'
    ]

    if is_ohos
        cflags += [
            '-D__MUSL__'
        ] + clang_flags
        if is_rosen
            cflags += [
                '-DUSE_ROSEN',
                '-O0',
                # '-DUSE_MMAP' # TODO: find approach to get rid of mmap
                # '-DDEBUG_DRAW'
            ]
        endif
    endif

    if is_macos
        cflags += ['-Wno-unused', '-DSK_METAL', '-DSKOALA_USE_METAL']
    endif

    if is_ios
        cflags += ['-Wno-unused', '-DSK_BUILD_FOR_IOS', '-DSK_METAL', '-DSKOALA_USE_METAL']
        sources += [
            src / 'ios/engine.mm'
        ]
    endif

    if is_android_graphics
        cflags += [
            '-Wno-unused',
            '-DUSE_ANDROID_GRAPHICS',
        ]
    elif is_android
        cflags += [
            '-Wno-unused',
        ]
        sources += [
            src / 'android/engine.cc'
        ]
    endif

    # The platform macros come from the machine file's [properties].
    cflags += platform_defines

    if is_linux
        ldflags += ['-fPIC', '-shared', '-lpthread']

        if has_wayland
            deps += [wayland_dep]
        endif

        if not variant_headless
            if family == 'aarch64'
                ldflags += ['-lEGL', '-lGLESv2', '-lGL', '-lX11']
            else
                ldflags += ['-lGL', '-lX11']
            endif
        endif
    elif is_macos
        ldflags += [
            '-fPIC',
            '-shared',
            '-lpthread',
            '-framework', 'Metal',
            '-framework', 'AppKit'
        ]
    elif is_ios
        ldflags += [
            '-fPIC',
            '-shared',
            '-lpthread',
            '-Wl,-dead_strip',
            '-Wl,-x',
            '-Wl,-S',
            '-framework', 'Metal',
            '-framework', 'UIKit',
            '-framework', 'Foundation',
            '-framework', 'CoreText',
            '-framework', 'CoreGraphics',
            '-framework', 'CoreFoundation',
            '-lobjc',
            # NOTE: install_name uses .so (not platform_suffix) because PandaVM loads modules as .so,
            # and both dyld and PandaVM must resolve to the same file to avoid duplicate loading.
            '-Wl,-install_name,@rpath/lib' + library_name + '.so',
            '-Wl,-rpath,@loader_path'
        ]
    elif is_windows
        ldflags += [
            '-lstdc++',
            '-lopengl32',
            '-latomic',
            '-lwinpthread'
        ]
    endif

    if is_android
        ldflags += [
            '-lEGL',
            '-lGLESv3',
            '-landroid',
            '-llog',
            '-static-libstdc++'
        ]
    endif

    if is_ohos
        if is_rosen
            ldflags += [
                '-lhilog_ndk.z',
                '-lace_ndk.z',
                '-lace_napi.z',
                '-luv',
                '-lnative_drawing',
                '-lnative_window',
                '-lnative_image',
                '-limage_packer',
                '-limage_source',
                '-lpixelmap',
                '-static-libstdc++'
            ]
        else
            ldflags += [
                '-lEGL',
                '-lGLESv3',
                '-lhilog_ndk.z',
                '-lace_ndk.z',
                '-lace_napi.z',
                '-luv',
                '-static-libstdc++'
            ]
        endif
    endif

    if is_windows
        # gcc LTO objects fail to resolve inline ctors against the
        # clang-built mingw skia prebuilt (undefined .lto_priv clones)
        override_opts = ['b_lundef=false', 'b_lto=false']
    else
        override_opts = ['b_lundef=false']
    endif

    if is_ohos
        sources_xcomponent = [
            interop_src / 'common-interop.cpp',
            interop_src / 'interop-logging.cpp',
            src / 'ohos/engine.cc',
        ]
        include_dirs_variant = include_dirs + include_dirs_ohos + include_dirs_ani
        variant_sources = sources_xcomponent + sources + sources_ani
    else
        include_dirs_variant = include_dirs + include_dirs_ani + include_dirs_glfw
        variant_sources = sources + sources_ani + sources_glfw
    endif

    # Meson names a target's output after the target, so each extra variant
    # builds under a private name and the install script copies it to the
    # loader-visible `libGraphicsNativeModule.so` in the variant directory.
    # The root variant keeps the plain name: it is the file other programs
    # link against, and on ELF the linker records meson's SONAME (the target
    # name) as DT_NEEDED — a renamed root would ask for a library that does
    # not exist at runtime. Variants are only dlopened by name, where the
    # SONAME does not have to match.
    variant_suffix = ''
    if variant_dir != ''
        variant_suffix = '_' + backend.replace('-', '_')
        if variant_headless
            variant_suffix += '_headless'
        endif
    endif
    variant_lib = shared_library(library_name + variant_suffix,
        variant_sources,
        override_options: override_opts,
        install: false,
        name_prefix: 'lib',
        name_suffix: 'so',
        include_directories: include_dirs_variant,
        cpp_args: cflags + cflags_ani,
        objcpp_args: cflags + cflags_ani + ['-fobjc-arc'],
        link_args: ldflags,
        dependencies: deps
    )

    meson.add_install_script(
        python,
        meson.current_source_dir() / 'meson/install-variant.py',
        variant_lib,
        variant_dir,
        'lib' + library_name + (is_windows ? '.dll' : '.so')
    )
endforeach

# Headers and data are platform assets, not variant assets: install them once.
if is_ios
    install_headers(
        'src/cpp/ios/engine.h',
        install_dir: 'include/graphics/ios'
    )
endif

if is_android
    install_headers(
        'src/cpp/android/engine.h',
        'src/cpp/android/android-interop.h',
        'src/cpp/android/android-redrawer.h',
        'src/cpp/a11y/AccessibilityTreeHost.h',
        install_dir: 'include/graphics/android'
    )
endif

if is_windows
    install_data(subproject('skia').get_variable('icudtl_file'), install_dir: 'build')
endif
