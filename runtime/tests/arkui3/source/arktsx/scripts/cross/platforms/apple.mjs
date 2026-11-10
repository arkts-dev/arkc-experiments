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
 * Machine files for the three darwin platforms: darwin-macos, darwin-ios and
 * darwin-ios-simulator.
 *
 * Two toolchains, and a cross file can only express one of them:
 *
 *   apple    — Apple's clang/clang++ from PATH (Xcode), told explicitly which
 *              SDK and architecture to target through -isysroot/-arch. This is
 *              the only toolchain that can build either iOS variant.
 *   osxcross — the wrapper compilers from an osxcross build (Linux and other
 *              non-darwin hosts). Each wrapper name carries the target triple,
 *              so no -arch/-isysroot is emitted for macOS.
 *
 * osxcross builds no iOS wrappers at all, so darwin-ios + osxcross fails
 * regardless of the host. `auto` therefore resolves to apple on a darwin host
 * and to osxcross elsewhere, which is why `--platform darwin-ios` on Linux
 * errors out with a hint.
 *
 * The SDK is not a parameter any more: it is implied by the platform, so
 * darwin-ios is the device and darwin-ios-simulator the simulator.
 */

import fs from 'node:fs';
import path from 'node:path';
import url from 'node:url';
import { spawnSync } from 'node:child_process';

import { CrossError, DARWIN_PLATFORMS, hostMachineFor, hostMachineSection } from '../targets.mjs';
import { findOnPath } from '../executables.mjs';

const HERE = path.dirname(url.fileURLToPath(import.meta.url));

/**
 * @koalaui/interop's C++ headers, resolved from this file rather than from the
 * cwd: the generator is run from a package directory (e.g. arktsx/libc), while
 * the headers live in the repo root's node_modules.
 */
const INTEROP_CPP = path.join(HERE, '..', '..', '..', '..', 'node_modules', '@koalaui', 'interop', 'src', 'cpp');

/** Deployment target, matching `iOS: "16.3"` in framework/platforms/ios/project.yml. */
const IOS_MIN_VERSION = '16.3';

/** clang's -arch spelling per canonical arch. */
const CLANG_ARCHES = new Map([
    ['arm64', 'arm64'],
    ['x64', 'x86_64'],
]);

/**
 * osxcross wrapper names to try, in order. The set a tree was built with
 * depends on the SDK it was given: SDK 14.0 produces darwin23 wrappers, 15.0
 * produces darwin24. Exact names only — the rest of the wrappers (objc, ar,
 * ranlib, strip, pkg-config) are derived from the clang that was found.
 */
const OSXCROSS_CLANGS = new Map([
    ['arm64', ['arm64-apple-darwin23-clang', 'arm64-apple-darwin24-clang']],
    ['x64', ['x86_64-apple-darwin23-clang', 'x86_64-apple-darwin24-clang']],
]);

const OSXCROSS_HINT = 'Set OSXCROSS_BIN=<osxcross>/target/bin, install osxcross at ~/.osxcross, '
    + 'or add its bin directory to PATH.';

/** Toolchain to actually use: 'auto' is Xcode on a Mac, osxcross everywhere else. */
function resolveToolchain(toolchain) {
    if (toolchain && toolchain !== 'auto') {
        return toolchain;
    }
    return process.platform === 'darwin' ? 'apple' : 'osxcross';
}

/**
 * Path of an Apple SDK, asked of the host's Xcode. APPLE_SDK_PATH short-circuits
 * the lookup so machine files can be generated (and inspected) off a Mac; it is
 * also what makes the emitter testable on Linux.
 */
function findSdkPath(sdk, log) {
    const injected = process.env.APPLE_SDK_PATH;
    if (injected) {
        log(`Using the ${sdk} SDK from APPLE_SDK_PATH: ${injected}`);
        return injected.trim();
    }

    const xcrun = spawnSync('xcrun', ['--sdk', sdk, '--show-sdk-path'], { encoding: 'utf8' });
    const sdkPath = xcrun.error ? '' : String(xcrun.stdout || '').trim();
    if (xcrun.error || xcrun.status !== 0 || !sdkPath) {
        throw new CrossError(`Cannot find the ${sdk} SDK: xcrun is not usable.`,
            'Building against the Apple toolchain needs macOS with Xcode installed — '
            + 'set APPLE_SDK_PATH=<sdk root> to emit the file without xcrun.',
            { unavailable: true });
    }
    log(`Using the ${sdk} SDK: ${sdkPath}`);
    return sdkPath;
}

function appleItems({ platform, arch, sdk, log }) {
    const clangArch = CLANG_ARCHES.get(arch);
    const isIos = platform !== 'darwin-macos';
    const cflags = ['-arch', clangArch];

    if (isIos) {
        cflags.push(
            '-isysroot', findSdkPath(sdk, log),
            `-m${sdk}-version-min=${IOS_MIN_VERSION}`,
            '-D_LIBCPP_DISABLE_AVAILABILITY',
            `-I${INTEROP_CPP}`,
            `-I${path.join(INTEROP_CPP, 'types')}`,
        );
    }

    const hostMachine = hostMachineFor({ platform, arch });

    return [
        {
            section: 'binaries',
            entries: [
                { key: 'c', value: 'clang' },
                { key: 'cpp', value: 'clang++' },
                { key: 'objcpp', value: 'clang++' },
                { key: 'ar', value: 'ar' },
                { key: 'strip', value: 'strip' },
            ],
        },
        {
            section: 'built-in options',
            entries: [
                { key: 'c_args', value: cflags },
                { key: 'c_link_args', value: cflags },
                { key: 'cpp_args', value: cflags },
                { key: 'cpp_link_args', value: cflags },
                { key: 'objcpp_args', value: cflags },
                { key: 'objcpp_link_args', value: cflags },
            ],
        },
        hostMachineSection(hostMachine),
    ];
}

/** Directories to look for osxcross wrappers in, most explicit first. */
function osxcrossDirs() {
    const dirs = [];
    const configured = process.env.OSXCROSS_BIN;
    if (configured) {
        dirs.push(configured);
        dirs.push(path.join(configured, 'target', 'bin'));
    }
    dirs.push(path.join(process.env.HOME || '', '.osxcross', 'target', 'bin'));
    return dirs;
}

/**
 * Locates an osxcross clang: OSXCROSS_BIN, then ~/.osxcross/target/bin, then
 * PATH. Wrappers found in a directory are emitted as absolute paths (so the
 * file works whether or not that directory is exported), wrappers found on PATH
 * as bare names (so the file stays portable).
 */
function findOsxcrossClang(arch, log) {
    const names = OSXCROSS_CLANGS.get(arch);

    for (const dir of osxcrossDirs()) {
        if (!dir || !fs.existsSync(dir)) {
            continue;
        }
        for (const name of names) {
            const candidate = path.join(dir, name);
            if (fs.existsSync(candidate)) {
                log(`Using osxcross from ${dir}`);
                return candidate;
            }
        }
    }

    for (const name of names) {
        if (findOnPath(name)) {
            log(`Using osxcross from PATH: ${name}`);
            return name;
        }
    }

    throw new CrossError(`Cannot find an osxcross macOS compiler for ${arch} `
        + `(tried ${names.join(', ')}).`, OSXCROSS_HINT, { unavailable: true });
}

/** The binaries section the osxcross wrappers provide, derived from the clang that was found. */
function osxcrossBinaries(clangPath) {
    const tool = (name) => {
        const prefix = path.basename(clangPath).replace(/clang(\+\+)?$/, '');
        return path.isAbsolute(clangPath) ? path.join(path.dirname(clangPath), prefix + name) : prefix + name;
    };
    return [
        { key: 'c', value: clangPath },
        { key: 'cpp', value: tool('clang++') },
        { key: 'objc', value: tool('clang') },
        { key: 'objcpp', value: tool('clang++') },
        { key: 'ar', value: tool('ar') },
        { key: 'ranlib', value: tool('ranlib') },
        { key: 'strip', value: tool('strip') },
        // 'pkg-config' (not the deprecated 'pkgconfig' spelling the old template used)
        { key: 'pkg-config', value: tool('pkg-config') },
    ];
}

function osxcrossItems({ arch, log }) {
    const clangPath = findOsxcrossClang(arch, log);
    const hostMachine = hostMachineFor({ platform: 'darwin-macos', arch });

    // The wrappers already pass the SDK and the target architecture to clang;
    // only the deployment target is worth stating explicitly. The SDK bound is
    // pinned just below the macOS 13.3 that added std::to_chars(float): the
    // interop headers gate on __MAC_OS_X_VERSION_MAX_ALLOWED and fall back to
    // snprintf, which keeps the 11.0 deployment honest. Disabling libc++
    // availability instead (as the iOS branch does) would compile the to_chars
    // call against an 11.0 target and only fail at launch on macOS 11–13.2,
    // whose libc++ has no such symbol. AvailabilityInternal.h honors a
    // command-line __MAC_OS_X_VERSION_MAX_ALLOWED only when the min is given
    // too — it would otherwise redefine the max from the SDK.
    const cflags = [
        '-mmacosx-version-min=11.0',
        '-D__MAC_OS_X_VERSION_MIN_REQUIRED=110000',
        '-D__MAC_OS_X_VERSION_MAX_ALLOWED=130200',
    ];

    return [
        {
            section: 'binaries',
            entries: osxcrossBinaries(clangPath),
        },
        {
            section: 'built-in options',
            entries: [
                { key: 'c_args', value: cflags },
                { key: 'cpp_args', value: cflags },
                { key: 'c_link_args', value: cflags },
                { key: 'cpp_link_args', value: cflags },
            ],
        },
        hostMachineSection(hostMachine),
    ];
}

export function describe({ platform, arch, sdk, toolchain, log }) {
    if (!DARWIN_PLATFORMS.has(platform)) {
        throw new CrossError(`The apple platform module handles the darwin platforms, not "${platform}".`);
    }

    const effectiveToolchain = resolveToolchain(toolchain);

    if (effectiveToolchain === 'osxcross') {
        if (platform !== 'darwin-macos') {
            throw new CrossError(`${platform} cannot be built with osxcross: osxcross ships no iOS wrappers.`,
                'iOS needs macOS with Xcode — generate its machine files on a Mac.',
                { unavailable: true });
        }
        return osxcrossItems({ arch, log });
    }

    return appleItems({ platform, arch, sdk, log });
}
