project('curl-bin', 'c',
    version: '8.8.0',
    default_options: ['buildtype=release']
)

archs = { 'x86_64': 'x64', 'aarch64': 'arm64', 'armv7-a': 'arm32', 'wasm32': 'wasm' }

# meson has no 'macos' or 'ios' system: Apple targets are all 'darwin' and the
# subsystem says which one (meson >= 1.2). Other systems have no subsystem of
# their own, so the system name stands in for it.
system = target_machine.system()
subsystem = system == 'darwin' ? target_machine.subsystem() : system

# Prebuilt directory naming, kept from when ios was a system of its own: the
# simulator writes 'ios' here and 'iosSim' below, via download_os. Meson forbids
# nested ternaries, hence the lookup table.
apple_os = { 'macos': 'macos', 'ios': 'ios', 'ios-simulator': 'ios' }
os = system == 'darwin' ? apple_os.get(subsystem, subsystem) : system

cpu = target_machine.cpu()
arch = archs.get(cpu, cpu)
arch_raw = cpu  # Keep original CPU name for fallback path lookup

# Map CPU to Android prebuilt directory names (used by local build.sh)
android_prebuilt_archs = { 'aarch64': 'arm64-v8a', 'armv7-a': 'armeabi-v7a', 'x86_64': 'x86_64', 'x86': 'x86' }
android_prebuilt_arch = android_prebuilt_archs.get(cpu, arch)
# Map CPU to iOS prebuilt directory names (used by local build.sh)
ios_prebuilt_archs = { 'aarch64': 'arm64', 'x86_64': 'x86_64' }
ios_prebuilt_arch = ios_prebuilt_archs.get(cpu, arch)
# Map CPU to OHOS prebuilt directory names
ohos_prebuilt_archs = { 'aarch64': 'arm64', 'armv7-a': 'arm32' }
ohos_prebuilt_arch = ohos_prebuilt_archs.get(cpu, arch)
# Adjust for simulator variant
# download_os is used for URL construction in get_prebuilt.mjs
# iOS simulator prebuilts use 'iosSim' as the target name
download_os = os
if subsystem == 'ios-simulator'
    download_os = 'iosSim'
    if cpu == 'aarch64'
        ios_prebuilt_arch = 'arm64-simulator'
    endif
endif
if os == 'android'
    prebuilt_arch = android_prebuilt_arch
elif os == 'ios'
    prebuilt_arch = ios_prebuilt_arch
elif os == 'ohos'
    prebuilt_arch = ohos_prebuilt_arch
else
    prebuilt_arch = arch
endif

is_debug = get_option('buildtype') == 'debug'

buildtype = '@0@-@1@-@2@'.format(get_option('buildtype'), download_os, arch)

fs = import('fs')

# Function to get environment variable in meson
# We'll use run_command to check LIBCURL_BUILD_DIR
getenv_res = run_command('sh', '-c', 'echo $LIBCURL_BUILD_DIR', check: false)
libcurl_build_dir = getenv_res.stdout().strip()

# Priority: 1. curl_dir option, 2. LIBCURL_BUILD_DIR env, 3. local prebuilt, 4. download, 5. system curl
curl_dir = get_option('curl_dir')
use_system_curl = false
if curl_dir == ''
    if libcurl_build_dir != '' and fs.is_dir(libcurl_build_dir)
        curl_dir = libcurl_build_dir
        message('Using curl from LIBCURL_BUILD_DIR: ' + curl_dir)
    elif fs.is_dir('../../prebuilt/' + os + '/' + prebuilt_arch)
        curl_dir = '../../prebuilt/' + os + '/' + prebuilt_arch
        message('Using local prebuilt ' + os + ' directory')
    elif fs.is_dir('../../prebuilt/' + os + '/' + arch_raw)
        curl_dir = '../../prebuilt/' + os + '/' + arch_raw
        message('Using local prebuilt ' + os + ' directory (raw arch)')
    else
        curl_version = get_option('version')
        if curl_version == ''
            # The Nexus prebuilt folder has no -ohos- archive under the 8.8.0
            # version this subproject declares; OHOS publishes 8.20.0. Keeping
            # the choice here means the uniform compile:native:<target> scripts
            # stay free of per-platform options.
            curl_version = os == 'ohos' ? '8.20.0' : meson.project_version()
        endif

        # Default prebuilt location (downloaded)
        curl_dir = 'prebuilt' / curl_version / buildtype

        # Download prebuilt if missing or empty
        if not fs.is_dir(curl_dir) or not fs.is_dir(curl_dir / 'include')
            message('Downloading curl prebuilt...')
            res = run_command('node', 'get_prebuilt.mjs',
                '--version=' + curl_version,
                '--target=' + download_os,
                '--machine=' + arch,
                '--prefix=' + prebuilt_arch,
                '--build-type=' + get_option('buildtype'),
                capture: true, check: false)
            if res.returncode() != 0 or not fs.is_dir(curl_dir / 'include')
                warning('Download failed, trying system curl')
                use_system_curl = true
                curl_dir = ''
            endif
        endif
    endif
else
    if meson.is_subproject() and not fs.is_absolute(curl_dir)
        # Set path relative to source root
        curl_dir = '..' / '..' / curl_dir
    endif
endif

if use_system_curl
    curl_bin_dir = ''
    curl_inc_dir = ''
    message('Using system curl')
else
    if fs.is_absolute(curl_dir)
        curl_bin_dir = curl_dir / 'lib'
        curl_inc_dir = curl_dir / 'include'
    else
        curl_bin_dir = meson.current_source_dir() / curl_dir / 'lib'
        curl_inc_dir = meson.current_source_dir() / curl_dir / 'include'
    endif

    message('Using curl from ' + curl_dir)
    message('Curl lib dir: ' + curl_bin_dir)
    message('Curl include dir: ' + curl_inc_dir)
endif

c = meson.get_compiler('c')

if use_system_curl
    curl_libs = [c.find_library('curl', required: true)]
else
    curl_include_dirs = include_directories(curl_dir / 'include')
    curl_libs = [
        c.find_library('curl', dirs: curl_bin_dir, required: true, static: true),
    ]
endif

# If curl was built with OpenSSL static linking, we may also need crypto and ssl
# Only needed for prebuilt curl; system curl already links via system paths
openssl_libs = []
if not use_system_curl
    if c.find_library('ssl', dirs: curl_bin_dir, required: false, static: true).found()
        openssl_libs += c.find_library('ssl', dirs: curl_bin_dir, static: true)
    endif
    if c.find_library('crypto', dirs: curl_bin_dir, required: false, static: true).found()
        openssl_libs += c.find_library('crypto', dirs: curl_bin_dir, static: true)
    endif
endif

# Curl may depend on zlib (Android NDK provides it)
zlib_lib = c.find_library('z', required: false)
if not zlib_lib.found()
    # Try alternative names
    zlib_lib = c.find_library('zlib', required: false)
endif

# Curl may depend on libpsl (Public Suffix List)
psl_lib = c.find_library('psl', required: false)
if not psl_lib.found()
    # Try alternative names
    psl_lib = c.find_library('psl-5', required: false)
endif

# Windows-specific dependencies
bcrypt_lib = []
if os == 'windows'
    bcrypt = c.find_library('bcrypt', required: true)
    bcrypt_lib = [bcrypt]
endif

# Collect all dependencies
all_deps = curl_libs + openssl_libs + bcrypt_lib
if zlib_lib.found()
    all_deps += zlib_lib
endif
if psl_lib.found()
    all_deps += psl_lib
endif

curl_compile_args = []
if os == 'windows'
    curl_compile_args += ['-DCURL_STATICLIB']
endif

curl_dep = declare_dependency(
    include_directories: curl_include_dirs,
    dependencies: all_deps,
    compile_args: curl_compile_args,
)

summary({
    'Curl root': meson.current_source_dir() / curl_dir,
    'Curl binaries': curl_bin_dir,
    'Build type': buildtype,
})
