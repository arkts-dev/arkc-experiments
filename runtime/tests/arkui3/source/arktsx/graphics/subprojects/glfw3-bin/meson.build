project('glfw3-bin', 'cpp',
    version: '3.4',
    default_options: ['cpp_std=c++17'])

# Prebuilt directory naming for the systems meson spells differently.
oses = { 'emscripten': 'wasm', 'windows': 'win64'}
archs = { 'x86_64': 'x64', 'aarch64': 'arm64', 'wasm32': 'wasm' }

# meson has no 'macos' system: Apple targets are 'darwin', and the subsystem
# (meson >= 1.2) is what names which one — 'macos' for a macOS build.
system = target_machine.system()
subsystem = system == 'darwin' ? target_machine.subsystem() : system
os = system == 'darwin' ? subsystem : oses.get(system, system)

arch = target_machine.cpu()
arch = archs.get(arch, arch)

fs = import('fs')

glfw_dir = get_option('glfw_dir')
if glfw_dir == ''
    glfw_version = get_option('version')
    if glfw_version == ''
        glfw_version = meson.project_version()
    endif

    os_name = os.to_upper()

    glfw_dir = 'prebuilt/glfw-' + glfw_version + '.bin.' + os_name + '.' + arch

    if not fs.is_dir(glfw_dir / 'include')
        run_command('node', 'get_prebuilt.mjs',
            '--version=' + glfw_version,
            '--target=' + os_name,
            '--machine=' + arch,
            capture: true, check: true)
    endif
else
    if meson.is_subproject()
        # Set path relative to source root
        glfw_dir = '..' / '..' / glfw_dir
    endif
endif

glfw_bin_dir = ''
glfw_lib_file = ''

if os == 'linux'
    glfw_bin_dir = meson.current_source_dir() / glfw_dir / 'lib'
    glfw_lib_file = glfw_bin_dir / 'libglfw3.a'
endif

if os == 'macos'
    glfw_bin_dir = meson.current_source_dir() / glfw_dir / 'lib'
    glfw_lib_file = glfw_bin_dir / 'libglfw3.a'
endif

if os == 'win64'
    glfw_bin_dir = meson.current_source_dir() / glfw_dir / 'lib'
    glfw_lib_file = glfw_bin_dir / 'libglfw3.a'
endif

glfw_include_dirs = [
    glfw_dir / 'include',
]

# Use custom_target to turn the prebuilt .a into a proper meson build target.
# Patches are applied during prebuilt creation (third-party/glfw/build.sh),
# not here. The prebuilt shipped in the zip should already contain all patches.
glfw_lib = custom_target('glfw3-prebuilt',
    command: ['cp', '@INPUT@', '@OUTPUT@'],
    input: files(glfw_lib_file),
    output: 'libglfw3.a',
)

glfw_dep = declare_dependency(
    include_directories: glfw_include_dirs,
    link_with: glfw_lib,
)
