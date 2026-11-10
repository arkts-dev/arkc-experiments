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
 * Windows machine files, in two flavours:
 *
 *   mingw    — the gcc cross-compiler (`x86_64-w64-mingw32-gcc`) from PATH, with
 *              wine64 as the exe_wrapper. This is what `--platform windows`
 *              means, and what the packages' `compile:native:windows-x64` scripts and
 *              their meson files (which link -lwinpthread and friends) expect.
 *              x64 only: that is the triple the bundled prebuilts are built for.
 *   clang-cl — LLVM's MSVC-flavoured driver against an xwin CRT (WINCRT_HOME),
 *              LLVM_HOME or PATH for the driver. Selected with
 *              `--toolchain clang-cl`, and the only one of the two that also
 *              does x86.
 */

import fs from 'node:fs';
import path from 'node:path';
import { CrossError, hostMachineFor, hostMachineSection } from '../targets.mjs';
import { findOnPath } from '../executables.mjs';

const WINDOWS_CPUS = new Map([
    ['x64', 'x86_64'],
    ['x86', 'x86'],
]);

/** The mingw triple each canonical arch maps to; x64 is the only one we build. */
const MINGW_TRIPLES = new Map([
    ['x64', 'x86_64-w64-mingw32'],
]);

const MINGW_HINT = 'Install the MinGW-w64 cross-compiler (e.g. `apt-get install '
    + 'gcc-mingw-w64-x86-64 g++-mingw-w64-x86-64`), or generate the clang-cl file with '
    + '--toolchain clang-cl.';

/** mingw unless the caller asked for the clang-cl CRT build. */
function resolveToolchain(toolchain) {
    return toolchain === 'clang-cl' ? 'clang-cl' : 'mingw';
}

export function describe({ arch, toolchain, log }) {
    return resolveToolchain(toolchain) === 'clang-cl'
        ? clangClItems({ arch, log })
        : mingwItems({ arch, log });
}

function mingwItems({ arch, log }) {
    const triple = MINGW_TRIPLES.get(arch);
    if (!triple) {
        throw new CrossError(`Unsupported arch "${arch}" for the mingw toolchain.`,
            `One of: ${[...MINGW_TRIPLES.keys()].join(', ')} — or use --toolchain clang-cl.`);
    }

    for (const tool of ['gcc', 'g++']) {
        if (!findOnPath(`${triple}-${tool}`)) {
            throw new CrossError(`Cannot find the MinGW-w64 cross-compiler (${triple}-${tool}).`,
                MINGW_HINT,
                { unavailable: true });
        }
    }
    log(`Using the MinGW-w64 toolchain: ${triple}-gcc`);

    const hostMachine = hostMachineFor({ platform: 'windows', arch });

    return [
        {
            section: 'binaries',
            entries: [
                { key: 'c', value: `${triple}-gcc` },
                { key: 'cpp', value: `${triple}-g++` },
                { key: 'ar', value: `${triple}-ar` },
                { key: 'windres', value: `${triple}-windres` },
                { key: 'strip', value: `${triple}-strip` },
                { key: 'exe_wrapper', value: 'wine64' },
            ],
        },
        hostMachineSection(hostMachine),
        {
            section: 'built-in options',
            entries: [
                { key: 'cpp_link_args', value: ['-lpsapi'] },
            ],
        },
    ];
}

function findLlvmBin(log) {
    let llvmHome = process.env.LLVM_HOME;
    if (!llvmHome) {
        llvmHome = process.platform === 'win32'
            ? path.join(process.env.ProgramFiles, 'LLVM')
            : '/usr/lib/llvm-14'; // Ubuntu
        if (fs.existsSync(llvmHome)) {
            log(`Using LLVM from ${llvmHome}`);
        } else {
            log('Using LLVM from PATH');
            llvmHome = null;
        }
    }
    return llvmHome ? (bin) => path.join(llvmHome, 'bin', bin) : (bin) => bin;
}

function clangClItems({ arch, log }) {
    const xwinHome = process.env.WINCRT_HOME;
    if (!xwinHome) {
        throw new CrossError('WINCRT_HOME is not set.',
            'Point WINCRT_HOME at an unpacked xwin CRT (containing crt/ and sdk/).');
    }
    log(`Using CRT from ${xwinHome}`);

    const cpu = WINDOWS_CPUS.get(arch);
    if (!cpu) {
        throw new CrossError(`Unsupported arch "${arch}" for Windows.`,
            `One of: ${[...WINDOWS_CPUS.keys()].join(', ')}`);
    }
    const llvmBin = findLlvmBin(log);

    const linkArgs = [
        `-L${xwinHome}/crt/lib/${cpu}`,
        `-L${xwinHome}/sdk/lib/um/${cpu}`,
        `-L${xwinHome}/sdk/lib/ucrt/${cpu}`,
    ];
    const includeDirs = [
        `/I${xwinHome}/crt/include`,
        `/I${xwinHome}/sdk/include/ucrt`,
        `/I${xwinHome}/sdk/include/um`,
        `/I${xwinHome}/sdk/include/shared`,
    ];

    const hostMachine = hostMachineFor({ platform: 'windows', arch });

    return [
        {
            section: 'binaries',
            entries: [
                // Ninja must have /I flags for feature detection, so adding them here
                { key: 'c', value: [llvmBin('clang-cl'), ...includeDirs] },
                { key: 'cpp', value: [llvmBin('clang-cl'), ...includeDirs] },
                { key: 'ar', value: llvmBin('llvm-lib') },
            ],
        },
        {
            section: 'built-in options',
            entries: [
                { key: 'c_args', value: ['-Wno-unused-local-typedef'] },
                { key: 'cpp_args', value: ['-Wno-unused-local-typedef'] },
                { key: 'c_link_args', value: [...linkArgs] },
                { key: 'cpp_link_args', value: [...linkArgs] },
            ],
        },
        hostMachineSection(hostMachine),
    ];
}
