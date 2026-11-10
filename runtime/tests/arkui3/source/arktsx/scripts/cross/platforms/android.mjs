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
 * Android machine files.
 *
 * Uses the NDK's per-target wrapper compilers — `<triple>-linux-android<api>-clang` —
 * rather than a generic clang with `--target=`: the wrapper encodes the API level
 * in its name, so it cannot silently drift from the app's minSdk.
 */

import fs from 'node:fs';
import path from 'node:path';
import { CrossError, ANDROID_API_DEFAULT, hostMachineFor, hostMachineSection } from '../targets.mjs';

const HOST_TAGS = new Map([
    ['linux', 'linux-x86_64'],
    ['darwin', 'darwin-x86_64'],
    ['win32', 'windows-x86_64'],
]);

const NDK_TRIPLES = new Map([
    ['arm64', 'aarch64'],
    ['x64', 'x86_64'],
]);

function hostTag() {
    const tag = HOST_TAGS.get(process.platform);
    if (!tag) {
        throw new CrossError(`Unsupported host platform "${process.platform}".`,
            'Android cross compilation is supported from Linux, macOS and Windows hosts.');
    }
    return tag;
}

/** NDK roots to try, most specific first: explicit env vars, then the newest SDK-managed NDK. */
function ndkCandidates() {
    const roots = [];
    for (const value of [process.env.NDK_HOME, process.env.ANDROID_NDK_ROOT, process.env.ANDROID_NDK]) {
        if (value) {
            roots.push(value);
        }
    }
    for (const sdkRoot of [process.env.ANDROID_SDK_ROOT, process.env.ANDROID_HOME]) {
        if (!sdkRoot) {
            continue;
        }
        const ndkDir = path.join(sdkRoot, 'ndk');
        if (!fs.existsSync(ndkDir)) {
            continue;
        }
        const versions = fs.readdirSync(ndkDir)
            .filter((name) => /^\d/.test(name))
            .sort((a, b) => a.localeCompare(b, undefined, { numeric: true }));
        for (let i = versions.length - 1; i >= 0; i--) {
            roots.push(path.join(ndkDir, versions[i]));
        }
    }
    return roots;
}

/**
 * NDK root, newest SDK-managed version first. Exported so callers can pass the
 * *same* NDK to meson's `-Dndk_dir` — resolving it separately in the cross file
 * and in the option could pick two different NDKs when several are installed.
 */
export function findNdkRoot() {
    const tag = hostTag();
    for (const root of ndkCandidates()) {
        if (root && fs.existsSync(path.join(root, 'toolchains', 'llvm', 'prebuilt', tag, 'bin'))) {
            return root;
        }
    }
    throw new CrossError('Cannot find the Android NDK.',
        'Set NDK_HOME, ANDROID_NDK_ROOT or ANDROID_NDK, or install an NDK under $ANDROID_HOME/ndk/<version>.',
        { unavailable: true });
}

export function describe({ arch, api, log }) {
    const apiLevel = api || ANDROID_API_DEFAULT;
    const ndk = findNdkRoot();
    log(`Using Android NDK: ${ndk}`);

    const binDir = path.join(ndk, 'toolchains', 'llvm', 'prebuilt', hostTag(), 'bin');
    const triple = NDK_TRIPLES.get(arch);
    const commandSuffix = process.platform === 'win32' ? '.cmd' : '';
    const exeSuffix = process.platform === 'win32' ? '.exe' : '';

    const clang = path.join(binDir, `${triple}-linux-android${apiLevel}-clang${commandSuffix}`);
    const clangxx = path.join(binDir, `${triple}-linux-android${apiLevel}-clang++${commandSuffix}`);
    if (!fs.existsSync(clang) || !fs.existsSync(clangxx)) {
        throw new CrossError(`The NDK has no API ${apiLevel} compiler for ${arch}: ${clang}`,
            'Install a newer NDK or pass a lower --api.',
            { unavailable: true });
    }

    const hostMachine = hostMachineFor({ platform: 'android', arch });
    const compileArgs = ['-fPIC', '-DANDROID', '-D__ANDROID__'];
    // --exclude-libs: static archives (ncnn, glslang, libc++abi) must not export
    // their symbols — a second C++ runtime in the process gets its __cxa_throw /
    // __dynamic_cast bound ahead of libc++_shared.so, and cross-runtime typeinfo
    // mismatches terminate the process with std::bad_cast.
    const linkArgs = ['-fPIC', '-Wl,--exclude-libs,ALL'];

    return [
        {
            section: 'binaries',
            entries: [
                { key: 'c', value: clang },
                { key: 'cpp', value: clangxx },
                { key: 'ar', value: path.join(binDir, `llvm-ar${exeSuffix}`) },
                { key: 'strip', value: path.join(binDir, `llvm-strip${exeSuffix}`) },
            ],
        },
        {
            section: 'built-in options',
            entries: [
                { key: 'c_args', value: compileArgs },
                { key: 'c_link_args', value: linkArgs },
                { key: 'cpp_args', value: compileArgs },
                {
                    comment: '--exclude-libs: static archives (ncnn, glslang, libc++abi) must not export\n'
                        + 'their symbols — a second C++ runtime in the process gets its __cxa_throw /\n'
                        + '__dynamic_cast bound ahead of libc++_shared.so, and cross-runtime typeinfo\n'
                        + 'mismatches terminate the process with std::bad_cast.',
                },
                { key: 'cpp_link_args', value: linkArgs },
            ],
        },
        hostMachineSection(hostMachine),
    ];
}
