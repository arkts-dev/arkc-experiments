project('skia', 'cpp',
    version: 'm152-2a9b593bab',
    default_options: ['cpp_std=c++20'])

# Prebuilt directory naming for the systems meson spells differently.
oses = { 'emscripten': 'wasm' }
archs = { 'x86_64': 'x64', 'armv8a': 'arm64', 'aarch64': 'arm64', 'wasm32': 'wasm' }

# meson has no 'macos' or 'ios' system: Apple targets are all 'darwin' and the
# subsystem says which one (meson >= 1.2). Other systems have no subsystem of
# their own, so the system name stands in for it.
system = target_machine.system()
subsystem = system == 'darwin' ? target_machine.subsystem() : system
os = system == 'darwin' ? subsystem : oses.get(system, system)

# Detect mingw toolchain: windows target with clang (not MSVC)
cxx = meson.get_compiler('cpp')
is_mingw = os == 'windows' and cxx.get_id() == 'clang'

# Prebuilt directory uses 'mingw' naming for clang-compiled windows binaries
arch = target_machine.cpu()
arch = archs.get(arch, arch)

is_debug = get_option('build_type') == 'Debug'

if subsystem == 'ios-simulator'
    os = 'iosSim'
endif
# Must be after the simulator check so prebuilt_os uses the corrected os value
prebuilt_os = is_mingw ? 'mingw' : os
buildtype = '@0@-@1@-@2@'.format(get_option('build_type'), prebuilt_os, arch)
if os == 'ohos'
    buildtype += '-musl'
endif

fs = import('fs')

skia_dir = get_option('skia_dir')
if skia_dir == ''
    skia_version = get_option('version')
    if skia_version == ''
        skia_version = meson.project_version()
    endif

    skia_dir = 'prebuilt' / skia_version / buildtype

    if not fs.is_dir(skia_dir / 'include')
        run_command('node', 'get_prebuilt.mjs',
            '--version=' + skia_version,
            '--target=' + os,
            '--machine=' + arch,
            '--build-type=' + get_option('build_type'),
            capture: true, check: true)
    endif
else
    if meson.is_subproject() and not fs.is_absolute(skia_dir)
        # Set path relative to source root
        skia_dir = '..' / '..' / skia_dir
    endif
endif

if fs.is_absolute(skia_dir)
    skia_bin_dir = skia_dir / 'out' / buildtype
else
    skia_bin_dir = meson.current_source_dir() / skia_dir / 'out' / buildtype
endif


message('Using Skia from ' + skia_dir, ' bin ' + skia_bin_dir)

skia_include_dirs = [
    skia_dir,
    skia_dir / 'src',
    skia_dir / 'src/ports',
    skia_dir / 'include',
    skia_dir / 'include/private',
    skia_dir / 'include/private/gpu',
    skia_dir / 'include/core',
    skia_dir / 'include/gpu',
    skia_dir / 'include/gpu/ganesh',
    skia_dir / 'include/gpu/ganesh/gl',
    skia_dir / 'include/effects',
    skia_dir / 'include/pathops',
    skia_dir / 'include/utils',
    skia_dir / 'include/codec',
    skia_dir / 'include/svg',
    skia_dir / 'modules/skparagraph/include',
    skia_dir / 'modules/skshaper/include',
    skia_dir / 'modules/skunicode/include',
    skia_dir / 'modules/svg/include',
    skia_dir / 'third_party/externals/harfbuzz/src',
    skia_dir / 'third_party/icu',
    skia_dir / 'third_party/externals/icu/source/common',
]

cxx = meson.get_compiler('cpp')
message('Skia bin dir for library search: ' + skia_bin_dir)
message('Directory exists: ' + fs.exists(skia_bin_dir).to_string())
skia_libs = [
    cxx.find_library('skresources', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('skparagraph', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('skia', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('svg', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('png', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('freetype2', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('webp_sse41', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('skunicode_core', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('skunicode_icu', dirs: skia_bin_dir, required: true, static: true),
    # icu must come after skunicode_icu: its udata glue references the embedded
    # icudtNN_dat symbol defined in libicu.a (left-to-right archive resolution)
    cxx.find_library('icu', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('webp', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('harfbuzz', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('expat', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('zlib', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('jpeg', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('jpeg12', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('jpeg16', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('skshaper', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('skcms', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('wuffs', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('bentleyottmann', dirs: skia_bin_dir, required: true, static: true),
    cxx.find_library('raw_ptr', dirs: skia_bin_dir, required: false, static: true),
]

if os != 'android'
    # PartitionAlloc static libs — present only when skia_use_partition_alloc=true
    # (older linux prebuilts; newer ones and android/ohos/ohos-musl build without
    # it). Linked as optional so a prebuilt lacking them simply skips them; a
    # prebuilt that has them MUST link them or libskia.a's PA references stay
    # undefined and the module fails to dlopen.
    # Not linked on android: the android prebuilt's liballocator_shim.a defines
    # Chromium's __wrap_malloc/__wrap_free/__wrap_realpath… hooks, whose bodies
    # call __real_* aliases that only exist when the final link passes matching
    # -Wl,--wrap=… flags. With skia_use_partition_alloc=false nothing references
    # them, so pulling the archive in just leaves __real_* undefined (dlopen
    # "cannot locate symbol __real_realpath").
    skia_libs += [
        cxx.find_library('allocator_core', dirs: skia_bin_dir, required: false, static: true),
        cxx.find_library('allocator_base', dirs: skia_bin_dir, required: false, static: true),
        cxx.find_library('allocator_shim', dirs: skia_bin_dir, required: false, static: true),
    ]
endif

skia_flags = [
    '-DNDEBUG',
    '-DSK_ALLOW_STATIC_GLOBAL_INITIALIZERS=1',
    '-DSK_FORCE_DISTANCE_FIELD_TEXT=0',
    '-DSK_GAMMA_APPLY_TO_A8',
    '-DSK_GAMMA_SRGB',
    '-DSK_SCALAR_TO_FLOAT_EXCLUDED',
    '-DSK_SUPPORT_GPU=1',
    '-DSK_GL',
    '-DSK_GANESH',
    '-DSK_SHAPER_HARFBUZZ_AVAILABLE',
    '-DSK_UNICODE_AVAILABLE',
    '-DSK_SUPPORT_OPENCL=0',
    '-DSK_UNICODE_AVAILABLE',
    '-DSK_ENABLE_PARAGRAPH',
    '-DSK_UNICODE_ICU_IMPLEMENTATION',
    '-DSK_FONTMGR_FCI_AVAILABLE',
    '-DSK_FONTMGR_FONTCONFIG_AVAILABLE',
    '-DSK_FONTMGR_FREETYPE_DIRECTORY_AVAILABLE',
    '-DSK_FONTMGR_FREETYPE_EMBEDDED_AVAILABLE',
    '-DSK_FONTMGR_FREETYPE_EMPTY_AVAILABLE',
    '-DSK_FONTMGR_ANDROID_AVAILABLE',
    '-DSK_SHAPER_PRIMITIVE_AVAILABLE',
    '-DSK_SHAPER_UNICODE_AVAILABLE',
    '-DSK_ENABLE_PRECOMPILE',
    '-DSK_DISABLE_TRACING',
    '-DSK_USE_PERFETTO',
    '-DSK_TYPEFACE_FACTORY_FREETYPE',
    '-DSK_R32_SHIFT=16',
    '-DSK_HAS_WUFFS_LIBRARY',
    '-DSK_XML',
    '-DU_DISABLE_RENAMING',
    '-DSK_USING_THIRD_PARTY_ICU',
]

skia_dep = declare_dependency(
    include_directories: skia_include_dirs,
    compile_args: skia_flags,
    dependencies: skia_libs,
)

if os == 'windows' and fs.exists(skia_dir / 'out' / buildtype / 'icudtl.dat')
    # mingw prebuilts embed ICU data in libicu.a instead of shipping icudtl.dat
    icudtl_file = files(skia_dir / 'out' / buildtype / 'icudtl.dat')
else
    icudtl_file = files()
endif

summary({
    'Skia root': meson.current_source_dir() / skia_dir,
    'Skia binaries': skia_bin_dir,
    'Build type': buildtype,
})
