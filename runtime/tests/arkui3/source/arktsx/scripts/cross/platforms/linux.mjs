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
 * Linux machine files.
 *
 * Two cases:
 *
 *   host arch   — the target machine *is* the build machine, so there is no
 *                 [host_machine] to write. It is still written (and passed as
 *                 --native-file) so that every target of a build-native.mjs run
 *                 has a file at a predictable path — and it names the host
 *                 compilers, because the ones meson would find by itself are the
 *                 distribution's `c++`, and on Linux that is gcc. See
 *                 `nativeItems` for why that cannot build this tree.
 *   other arch  — a real cross build, driven by the distribution's cross
 *                 toolchain (aarch64-linux-gnu-gcc and friends), which carries
 *                 its own sysroot. Building x86-64 binaries for an aarch64 host
 *                 is symmetric.
 */

import { CrossError, hostArch, hostMachineFor, hostMachineSection, platformArches } from '../targets.mjs';
import { findOnPath } from '../executables.mjs';

/** GNU triplet prefix of each cross toolchain, and the packages that provide it. */
const CROSS_TOOLCHAINS = new Map([
    ['arm64', { prefix: 'aarch64-linux-gnu', packages: 'gcc-aarch64-linux-gnu g++-aarch64-linux-gnu' }],
    ['x64', { prefix: 'x86_64-linux-gnu', packages: 'gcc-x86-64-linux-gnu g++-x86-64-linux-gnu' }],
]);

/** Tools a cross toolchain must provide for meson to configure and install. */
const CROSS_TOOLS = ['gcc', 'g++', 'ar', 'strip'];

function nativeItems({ platform, arch, log }) {
    // The host compilers are named rather than left to meson, because meson's
    // guess is the distribution's `c++` — which on Linux is gcc, and gcc cannot
    // build against the C++ library this platform's code is written for.
    //
    // `-stdlib=libc++` is not a preference here: the Filament prebuilts these
    // projects link (`subprojects/filament/prebuilt/v1.76.1/Release-linux-x64`)
    // are built against libc++, and their archives are full of `std::__1::`
    // symbols with no `__cxx11` ones. libc++ is clang's library; gcc has no
    // `-stdlib` flag at all, so an empty machine file does not produce a
    // somewhat-worse build — it produces `c++: error: unrecognized command-line
    // option '-stdlib=libc++'` from inside the interop sources, three levels
    // below the flag that caused it. Naming clang makes the build deterministic
    // instead of a function of which `c++` the host happens to point at.
    const missing = ['clang', 'clang++'].filter((name) => !findOnPath(name));
    if (missing.length > 0) {
        throw new CrossError(`No clang on PATH (missing ${missing.join(', ')}).`,
            'Install it (`apt install clang`), or the native build cannot link the libc++ prebuilts.');
    }
    log('Using clang/clang++ for the native build (libc++ prebuilts)');
    return [
        {
            comment: `${platform}-${arch} — native build, the target machine is this one.\n`
                + '\n'
                + 'No [host_machine] (meson already knows it) and no install location\n'
                + '(build-native.mjs passes the prefix to meson as --prefix).\n'
                + '[binaries] is here, and is the reason this file is not empty: the\n'
                + 'native toolchain on this platform is clang, not whatever `c++`\n'
                + 'resolves to, because the code builds against libc++ (see linux.mjs).',
        },
        {
            section: 'binaries',
            entries: [
                { key: 'c', value: 'clang' },
                { key: 'cpp', value: 'clang++' },
            ],
        },
    ];
}

function crossItems({ platform, arch, log }) {
    const toolchain = CROSS_TOOLCHAINS.get(arch);
    const missing = CROSS_TOOLS
        .map((tool) => `${toolchain.prefix}-${tool}`)
        .filter((name) => !findOnPath(name));
    if (missing.length > 0) {
        throw new CrossError(`No ${toolchain.prefix} cross toolchain on PATH (missing ${missing.join(', ')}).`,
            `Install it (\`apt install ${toolchain.packages}\`), or build on an ${arch} host.`);
    }
    log(`Using the ${toolchain.prefix} cross toolchain`);

    const hostMachine = hostMachineFor({ platform, arch });

    return [
        {
            section: 'binaries',
            entries: [
                { key: 'c', value: `${toolchain.prefix}-gcc` },
                { key: 'cpp', value: `${toolchain.prefix}-g++` },
                { key: 'ar', value: `${toolchain.prefix}-ar` },
                { key: 'strip', value: `${toolchain.prefix}-strip` },
            ],
        },
        hostMachineSection(hostMachine),
    ];
}

export function describe({ platform, arch, log }) {
    if (!platformArches(platform)) {
        throw new CrossError(`The linux platform module handles linux, not "${platform}".`);
    }
    return arch === hostArch() ? nativeItems({ platform, arch, log }) : crossItems({ platform, arch, log });
}
