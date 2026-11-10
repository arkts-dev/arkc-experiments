/*
 * Copyright (c) 2022-2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 * http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

/**
 * Target tables for meson machine-file generation.
 *
 * A target is (platform, arch) — everything the generated file name and the
 * [host_machine] section depend on. Toolchain discovery (which compilers and
 * flags to use) lives in ./platforms/*.mjs.
 *
 * Apple's targets are split by subsystem rather than by system: darwin-macos,
 * darwin-ios and darwin-ios-simulator are three platforms with their own
 * architectures. The [host_machine] system each of them reports stays the value
 * meson itself uses ('darwin' for macOS, 'ios' for both iOS variants), because
 * every meson.build in this repo maps 'darwin' to 'macos' and would otherwise
 * take the desktop branch for an iOS build.
 */

export const ANDROID_API_DEFAULT = 30;

/** Apple platforms. The darwin ones select between the two Apple toolchains. */
export const DARWIN_PLATFORMS = new Set(['darwin-macos', 'darwin-ios', 'darwin-ios-simulator']);

export const TOOLCHAINS = new Set(['auto', 'apple', 'osxcross']);

/**
 * Windows toolchains. `mingw` is the gcc cross-compiler from PATH (what the
 * `compile:native:windows-x64` scripts pass to meson, and what the package meson
 * files link against); `clang-cl` is LLVM's MSVC-flavoured driver with a xwin
 * CRT, selected with `--toolchain clang-cl`. The two are not interchangeable
 * and name their files differently — see `filenameFor`.
 */
export const WINDOWS_TOOLCHAINS = new Set(['auto', 'mingw', 'clang-cl']);

const ARCH_ALIASES = new Map([
    ['arm64', 'arm64'], ['aarch64', 'arm64'], ['arm64e', 'arm64'],
    ['x64', 'x64'], ['x86_64', 'x64'], ['amd64', 'x64'],
    ['arm32', 'arm32'], ['armv7', 'arm32'], ['armv7-a', 'arm32'], ['arm', 'arm32'],
    ['x86', 'x86'], ['i686', 'x86'],
    ['wasm32', 'wasm32'], ['wasm', 'wasm32'],
]);

/** Canonical arches per platform; the first entry is the default. */
const PLATFORM_ARCHES = new Map([
    ['linux', ['x64', 'arm64']],
    ['darwin-macos', ['arm64', 'x64']],
    ['darwin-ios', ['arm64']],
    ['darwin-ios-simulator', ['arm64', 'x64']],
    ['android', ['arm64', 'x64']],
    ['ohos', ['arm64', 'arm32']],
    ['wasm', ['wasm32']],
    ['windows', ['x64', 'x86']],
]);

const PLATFORM_SYSTEMS = new Map([
    ['linux', 'linux'],
    ['darwin-macos', 'darwin'],
    ['darwin-ios', 'darwin'],
    ['darwin-ios-simulator', 'darwin'],
    ['android', 'android'],
    ['ohos', 'ohos'],
    ['wasm', 'emscripten'],
    ['windows', 'windows'],
]);

/**
 * Subsystem per platform, following meson's convention: `darwin` is the system
 * for every Apple target and the subsystem says which one (meson >= 1.2).
 * Everywhere else a machine has no subsystem of its own and meson's own
 * detection reports the system name (mesonbuild/environment.py,
 * `detect_subsystem`), so the value below mirrors that — which is also what
 * keeps `target_machine.subsystem()` from raising on a file we generated: it
 * raises when the field is absent, and cross files are not detected, only read.
 *
 * Note that `ohos` is a *system* here, not android's `ohos` subsystem: in this
 * repo it is a system of its own, extending meson's list.
 */
const PLATFORM_SUBSYSTEMS = new Map([
    ['darwin-macos', 'macos'],
    ['darwin-ios', 'ios'],
    ['darwin-ios-simulator', 'ios-simulator'],
]);

/** The subsystem for a platform: the Apple variant, else the system name. */
export function subsystemFor({ platform }) {
    return PLATFORM_SUBSYSTEMS.get(platform) || PLATFORM_SYSTEMS.get(platform);
}

/**
 * Platform macros the C++ side is compiled with, published to meson.build
 * through the machine file's [properties] as `platform_defines` rather than
 * repeated as `if is_*: cflags += [...]` in every package. wasm gets none:
 * no module is built for it beyond libc's own wasm.ini experiment.
 */
const PLATFORM_DEFINES = new Map([
    ['linux', ['-DKOALA_LINUX']],
    ['darwin-macos', ['-DKOALA_MACOS']],
    ['darwin-ios', ['-DKOALA_MACOS', '-DKOALA_IOS']],
    ['darwin-ios-simulator', ['-DKOALA_MACOS', '-DKOALA_IOS']],
    ['android', ['-DKOALA_ANDROID']],
    ['ohos', ['-DKOALA_OHOS=1']],
    ['windows', ['-DKOALA_WINDOWS']],
]);

export function platformDefines({ platform }) {
    return PLATFORM_DEFINES.get(platform) || [];
}

const CPU_FAMILIES = {
    linux: { x64: 'x86_64', arm64: 'aarch64' },
    'darwin-macos': { arm64: 'aarch64', x64: 'x86_64' },
    'darwin-ios': { arm64: 'aarch64' },
    'darwin-ios-simulator': { arm64: 'aarch64', x64: 'x86_64' },
    android: { arm64: 'aarch64', x64: 'x86_64' },
    ohos: { arm64: 'aarch64', arm32: 'arm' },
    wasm: { wasm32: 'wasm32' },
    windows: { x64: 'x86_64', x86: 'x86' },
};

/** The iOS platform behind each SDK — the SDK is implied by the platform id. */
const SDK_FOR_PLATFORM = new Map([
    ['darwin-ios', 'iphoneos'],
    ['darwin-ios-simulator', 'iphonesimulator'],
]);

/** process.platform values, mapped to the platform they build for. */
const HOST_PLATFORMS = new Map([
    ['linux', 'linux'],
    ['darwin', 'darwin-macos'],
    ['win32', 'windows'],
]);

/** process.arch values, mapped to a canonical arch. */
const HOST_ARCHES = new Map([
    ['x64', 'x64'],
    ['arm64', 'arm64'],
    ['ia32', 'x86'],
    ['arm', 'arm32'],
]);

/**
 * Platforms whose host-arch target is a plain native build, and therefore gets
 * a machine file with nothing in it. Linux only for now: macOS keeps its
 * xcrun-based cross file, and Windows is not debugged yet.
 */
const NATIVE_HOST_PLATFORMS = new Set(['linux']);

/**
 * Platforms `--all` expands to, per host platform (build-native's target
 * matrix). Windows is listed for completeness but is not debugged yet. Note
 * that a linux host deliberately does *not* include the darwin platforms: the
 * osxcross generator still exists, but reaching it takes an explicit target.
 * wasm is not part of `--all` either: no package ships a wasm module, and the
 * one experiment (libc's wasm.ini) is reached by naming `wasm32` explicitly.
 */
export const HOST_TARGETS = new Map([
    ['linux', ['linux', 'android', 'ohos']],
    ['darwin-macos', ['darwin-macos', 'darwin-ios', 'darwin-ios-simulator', 'android', 'ohos']],
    ['windows', ['windows', 'android', 'ohos']],
]);

export const PLATFORM_NAMES = [...PLATFORM_ARCHES.keys()];

export class CrossError extends Error {
    /**
     * `unavailable` marks a target this host cannot build because its toolchain
     * is absent — no osxcross, no Xcode, no NDK, no MinGW, no OHOS SDK. It is
     * not a failure of the project: build-native reports it as "cross
     * compilation is not available" and skips the target. Everything else —
     * a malformed target, a compiler that exists but cannot build — stays a
     * hard error.
     */
    constructor(message, hint, { unavailable = false } = {}) {
        super(message);
        this.name = 'CrossError';
        this.hint = hint;
        this.unavailable = unavailable;
    }
}

function quoted(value) {
    return value === undefined ? 'undefined' : `"${value}"`;
}

/** The platform this process builds for, or undefined on an unsupported host. */
export function hostPlatform() {
    return HOST_PLATFORMS.get(process.platform);
}

/** The canonical arch of this process, or undefined on an unsupported one. */
export function hostArch() {
    return HOST_ARCHES.get(process.arch);
}

export function platformArches(platform) {
    return PLATFORM_ARCHES.get(platform);
}

/**
 * Target id: `<platform>-<arch>`, except for single-arch platforms, which are
 * named by the platform alone (wasm, darwin-ios). `--all` and the build/ and
 * prebuilts/ directories all use this form.
 */
export function idFor({ platform, arch }) {
    return PLATFORM_ARCHES.get(platform).length === 1 ? platform : `${platform}-${arch}`;
}

/** Splits a target id into a platform and an optional arch, longest platform first. */
export function parseTargetId(id) {
    let platform;
    for (const candidate of PLATFORM_ARCHES.keys()) {
        if (id === candidate || id.startsWith(`${candidate}-`)) {
            if (!platform || candidate.length > platform.length) {
                platform = candidate;
            }
        }
    }
    if (!platform) {
        throw new CrossError(`Unknown target ${quoted(id)}.`,
            `Targets are <platform>[-<arch>], e.g. linux-arm64. Platforms: ${PLATFORM_NAMES.join(', ')}`);
    }
    return { platform, arch: id === platform ? undefined : id.slice(platform.length + 1) };
}

/** Expands a target id into a fully resolved target. */
export function targetFromId(id) {
    return resolveTarget(parseTargetId(id));
}

/**
 * Every target `--all` covers on a host platform, as target ids. Platforms with
 * one architecture contribute one id ('wasm'); the rest contribute one per arch.
 */
export function allTargetIds(host = hostPlatform()) {
    const platforms = HOST_TARGETS.get(host);
    if (!platforms) {
        throw new CrossError(`--all is not supported on host platform ${quoted(host)}.`,
            `Known hosts: ${[...HOST_TARGETS.keys()].join(', ')}`);
    }
    const ids = [];
    for (const platform of platforms) {
        for (const arch of PLATFORM_ARCHES.get(platform)) {
            ids.push(idFor({ platform, arch }));
        }
    }
    return ids;
}

/**
 * File name convention for the *shared* machine files — the ones package.json
 * scripts reference as `--cross-file ./<name>.ini`. build-native.mjs keeps its
 * own per-target copies under build/<target id>.ini.
 */
export function filenameFor({ platform, arch, toolchain }) {
    switch (platform) {
    case 'linux': return `linux-${arch}.ini`;
    case 'darwin-macos': return `macos-${arch}.ini`;
    case 'darwin-ios': return `ios-${arch}.ini`;
    case 'darwin-ios-simulator': return `ios-simulator-${arch}.ini`;
    case 'android': return `android-${arch}.ini`;
    case 'ohos': return `ohos-${arch}.ini`;
    case 'wasm': return 'wasm.ini';
    // The two windows toolchains are not interchangeable, so they do not share
    // a file: a package's `compile:native:windows-x64` targets the mingw one, and the
    // clang-cl one keeps its own name (and is never the default).
    case 'windows': return toolchain === 'clang-cl'
        ? `windows-clang-${arch}.ini`
        : `windows-${arch}.ini`;
    default: throw new CrossError(`No file name convention for platform ${quoted(platform)}.`);
    }
}

export function hostMachineFor({ platform, arch }) {
    const cpu_family = CPU_FAMILIES[platform][arch];
    return {
        system: PLATFORM_SYSTEMS.get(platform),
        subsystem: subsystemFor({ platform }),
        cpu_family,
        cpu: hostCpuFor({ platform, arch }),
        endian: 'little',
    };
}

/**
 * `[host_machine] cpu`, which is finer-grained than cpu_family and is what
 * meson's own detection would report for each toolchain: the NDK reports
 * armv8a, and a 32-bit armv7 toolchain reports armv7-a. Packages key their
 * prebuilt directory names on it (curl and skia both look their arch up in a
 * map with 'armv8a' and 'armv7-a' as keys), so a machine file that said
 * 'aarch64' there would send them looking for prebuilts that never existed.
 */
function hostCpuFor({ platform, arch }) {
    return HOST_CPUS[platform]?.[arch] || CPU_FAMILIES[platform][arch];
}

const HOST_CPUS = {
    android: { arm64: 'armv8a', x64: 'x86_64' },
    ohos: { arm64: 'aarch64', arm32: 'armv7-a' },
};

/**
 * The `[host_machine]` section. Shared by every platform module so the field
 * list — and in particular `subsystem` — cannot drift between them.
 */
export function hostMachineSection(hostMachine) {
    return {
        section: 'host_machine',
        entries: [
            { key: 'system', value: hostMachine.system },
            { key: 'subsystem', value: hostMachine.subsystem },
            { key: 'cpu_family', value: hostMachine.cpu_family },
            { key: 'cpu', value: hostMachine.cpu },
            { key: 'endian', value: hostMachine.endian },
        ],
    };
}

/**
 * Validates a generation request and fills in the defaults.
 *
 * @param {{platform?: string, arch?: string, sdk?: string, api?: number, toolchain?: string}} options
 * @returns {{platform: string, arch: string, sdk?: string, api?: number, toolchain?: string,
 *            id: string, filename: string, machine: 'native'|'cross', hostMachine: object}}
 */
export function resolveTarget({ platform, arch, sdk, api, toolchain } = {}) {
    const arches = PLATFORM_ARCHES.get(platform);
    if (!arches) {
        throw new CrossError(`Unsupported platform ${quoted(platform)}.`,
            `One of: ${PLATFORM_NAMES.join(', ')}`);
    }

    let canonicalArch = arches[0];
    if (platform === 'linux' && (arch === undefined || arch === null || arch === '')) {
        // Building for the machine you are on is the useful default here; x64 is
        // only the first table entry for want of a better static ordering.
        canonicalArch = arches.includes(hostArch()) ? hostArch() : arches[0];
    } else if (arch !== undefined && arch !== null && arch !== '') {
        canonicalArch = ARCH_ALIASES.get(String(arch).toLowerCase());
        if (!canonicalArch || !arches.includes(canonicalArch)) {
            throw new CrossError(`Unsupported arch ${quoted(arch)} for platform "${platform}".`,
                `One of: ${arches.join(', ')}`);
        }
    }

    const resolvedSdk = SDK_FOR_PLATFORM.get(platform);
    if (sdk !== undefined && sdk !== resolvedSdk) {
        throw new CrossError(`"sdk" no longer selects the Apple subsystem (got ${quoted(sdk)} `
            + `for platform "${platform}").`,
            'Use darwin-ios (device) or darwin-ios-simulator instead of --sdk.');
    }

    let resolvedToolchain;
    if (DARWIN_PLATFORMS.has(platform)) {
        resolvedToolchain = toolchain || 'auto';
        if (!TOOLCHAINS.has(resolvedToolchain)) {
            throw new CrossError(`Unsupported toolchain ${quoted(toolchain)}.`,
                `One of: ${[...TOOLCHAINS].join(', ')}`);
        }
    } else if (platform === 'windows') {
        resolvedToolchain = toolchain || 'auto';
        if (!WINDOWS_TOOLCHAINS.has(resolvedToolchain)) {
            throw new CrossError(`Unsupported toolchain ${quoted(toolchain)}.`,
                `One of: ${[...WINDOWS_TOOLCHAINS].join(', ')}`);
        }
    } else if (toolchain !== undefined) {
        throw new CrossError(`"toolchain" is only meaningful for the darwin and windows `
            + `platforms (got platform "${platform}").`);
    }

    let resolvedApi;
    if (platform === 'android') {
        resolvedApi = api === undefined || api === null ? ANDROID_API_DEFAULT : Number(api);
        if (!Number.isInteger(resolvedApi) || resolvedApi <= 0) {
            throw new CrossError(`Invalid api level ${quoted(api)}.`, 'Expected a positive integer, e.g. 30.');
        }
    } else if (api !== undefined) {
        throw new CrossError(`"api" is only meaningful for Android (got platform "${platform}").`);
    }

    const native = NATIVE_HOST_PLATFORMS.has(platform) && canonicalArch === hostArch();

    return {
        platform,
        arch: canonicalArch,
        sdk: resolvedSdk,
        api: resolvedApi,
        toolchain: resolvedToolchain,
        id: idFor({ platform, arch: canonicalArch }),
        filename: filenameFor({ platform, arch: canonicalArch, toolchain: resolvedToolchain }),
        machine: native ? 'native' : 'cross',
        hostMachine: hostMachineFor({ platform, arch: canonicalArch }),
    };
}
