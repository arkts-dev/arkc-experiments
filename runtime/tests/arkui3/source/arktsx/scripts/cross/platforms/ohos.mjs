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
 * OpenHarmony machine files.
 *
 * Uses the SDK's plain clang with an explicit `--target=` and `--sysroot=`
 * rather than its `<triple>-unknown-linux-ohos-clang` wrappers: the wrappers
 * carry a different `-unknown-` triple spelling, and passing the triple
 * ourselves keeps the target, the sysroot and the `-L` search path visibly in
 * one place.
 *
 * SDK discovery: OHOS_NDK wins (it is the *native component* directory, i.e.
 * <sdk>/<version>/native, not the SDK root). Otherwise the SDK pinned by oh-tool
 * is resolved by importing ohconf.mjs/download.mjs — never by spawning
 * `npx oh-tool`. Note that ohConf() must be called with no argument here: its
 * cwd-relative path form only works when the process is started from a package
 * directory.
 *
 * Only arm64 (aarch64-linux-ohos) and arm32 (arm-linux-ohos) are supported;
 * targets.mjs rejects anything else before describe() is called.
 */

import fs from 'node:fs';
import path from 'node:path';

import { ohConf } from '../../../tools/ohos/cli/ohconf.mjs';
import { OH_SDK_COMPONENT, sdkInfo } from '../../../tools/ohos/cli/download.mjs';
import { CrossError, hostMachineFor, hostMachineSection } from '../targets.mjs';

/** arch -> target triple. The sysroot's per-arch lib dir is named after the triple, too. */
const OHOS_TRIPLES = new Map([
    ['arm64', 'aarch64-linux-ohos'],
    ['arm32', 'arm-linux-ohos'],
]);

function missingSdk(detail) {
    return new CrossError(
        `Cannot find the OpenHarmony native SDK${detail ? ` (${detail})` : ''}.`,
        'Set OHOS_NDK=<sdk>/<version>/native, or install the SDK pinned by oh-tool '
        + '(check .ohconf.json / $DEVECO_SDK_HOME).',
        { unavailable: true });
}

/** Verifies that a candidate native component directory really contains a toolchain. */
function checkNativeSdk(native, exeSuffix) {
    if (!fs.existsSync(native)) {
        throw missingSdk(native);
    }
    const clang = path.join(native, 'llvm', 'bin', `clang${exeSuffix}`);
    if (!fs.existsSync(clang)) {
        throw new CrossError(`The OpenHarmony SDK has no compiler: ${clang}`,
            'OHOS_NDK must point at the "native" component of an SDK, e.g. <sdk>/<version>/native.',
            { unavailable: true });
    }
}

/** Resolves the native SDK component: OHOS_NDK if set, else the oh-tool-pinned SDK. */
function findNativeSdk(log, exeSuffix) {
    const fromEnv = process.env.OHOS_NDK;
    if (fromEnv) {
        const native = path.resolve(fromEnv);
        checkNativeSdk(native, exeSuffix);
        log(`Using OHOS_NDK: ${native}`);
        return native;
    }

    let native = 'unknown';
    try {
        const sdkPath = ohConf().sdkPath(false);
        if (sdkPath) {
            native = sdkInfo(sdkPath, OH_SDK_COMPONENT.native).path;
        }
    } catch (err) {
        throw missingSdk(String(err && err.message || err));
    }
    if (!native || native === 'unknown') {
        throw missingSdk(native);
    }
    checkNativeSdk(native, exeSuffix);
    log(`Using OpenHarmony native SDK: ${native}`);
    return native;
}

export function describe({ arch, log }) {
    const triple = OHOS_TRIPLES.get(arch);
    const exeSuffix = process.platform === 'win32' ? '.exe' : '';
    const native = findNativeSdk(log, exeSuffix);

    const binDir = path.join(native, 'llvm', 'bin');
    const sysroot = path.resolve(native, 'sysroot');

    const compileArgs = [`--sysroot=${sysroot}`, `--target=${triple}`];
    const linkArgs = [...compileArgs, `-L${path.join(sysroot, 'usr', 'lib', triple)}`];

    const hostMachine = hostMachineFor({ platform: 'ohos', arch });

    return [
        {
            section: 'binaries',
            entries: [
                { key: 'c', value: path.join(binDir, `clang${exeSuffix}`) },
                { key: 'c_ld', value: path.join(binDir, `ld.lld${exeSuffix}`) },
                { key: 'cpp', value: path.join(binDir, `clang++${exeSuffix}`) },
                { key: 'cpp_ld', value: path.join(binDir, `ld.lld${exeSuffix}`) },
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
                { key: 'cpp_link_args', value: linkArgs },
            ],
        },
        hostMachineSection(hostMachine),
    ];
}
