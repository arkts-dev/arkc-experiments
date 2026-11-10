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
 * Machine-file generation API.
 *
 * Both entry points — this module (imported by build-native.mjs) and the
 * generate-cross.mjs CLI — go through generateCrossFile().
 */

import path from 'node:path';
import { createRequire } from 'node:module';

import { CrossError, platformDefines, resolveTarget } from './targets.mjs';
import { emitMachineFile } from './emit.mjs';

const require = createRequire(import.meta.url);

import * as android from './platforms/android.mjs';
import * as ohos from './platforms/ohos.mjs';
import * as linux from './platforms/linux.mjs';
import * as apple from './platforms/apple.mjs';
import * as wasm from './platforms/wasm.mjs';
import * as windows from './platforms/windows.mjs';

const PLATFORM_MODULES = new Map([
    ['linux', linux],
    ['darwin-macos', apple],
    ['darwin-ios', apple],
    ['darwin-ios-simulator', apple],
    ['android', android],
    ['ohos', ohos],
    ['wasm', wasm],
    ['windows', windows],
]);

/**
 * The `[properties]` section every package reads with
 * `meson.get_external_property()`: the target's architecture, the platform
 * macros its C++ wants, and where the interop headers are.
 *
 * They live here because a machine file is the only artifact that reaches every
 * build without being duplicated in each package's meson.build — and because
 * this generator is the one place that knows what a target is.
 */
function platformProperties(target) {
    let interopPackage;
    try {
        // Resolved from this file, not the cwd, so it works from anywhere.
        interopPackage = path.dirname(require.resolve('@koalaui/interop/package.json'));
    } catch (err) {
        throw new CrossError('Cannot resolve @koalaui/interop.',
            'Machine files point meson at its C++ headers — run `npm install` first.');
    }

    return [
        { key: 'arch', value: target.arch },
        { key: 'platform_defines', value: platformDefines(target) },
        { key: 'interop_package', value: interopPackage },
        { key: 'interop_src', value: path.join(interopPackage, 'src', 'cpp') },
    ];
}

/**
 * Generates the meson machine file for one target.
 *
 * @param {object} options
 * @param {string} options.platform   linux | darwin-macos | darwin-ios | darwin-ios-simulator |
 *                                    android | ohos | wasm | windows
 * @param {string} [options.arch]     per platform; the host arch for linux, arm64 elsewhere
 * @param {number} [options.api]      Android only: API level, default 30
 * @param {string} [options.toolchain] darwin-* only: auto (default) | apple | osxcross;
 *                                    windows only: auto (default) | mingw | clang-cl
 * @param {string} [options.output]   directory for the generated file, default process.cwd()
 * @param {string} [options.filename] override the file name (default: the shared convention)
 * @param {(line: string) => void} [options.log] diagnostics sink, default stderr
 * @returns {{path: string, kind: 'native'|'cross'}} the file and the meson flag it belongs to —
 *          `--native-file` for `native`, `--cross-file` for `cross`
 */
export function generateCrossFile(options = {}) {
    const target = resolveTarget(options);
    const log = options.log || ((line) => process.stderr.write(`${line}\n`));

    const describe = PLATFORM_MODULES.get(target.platform).describe;
    if (typeof describe !== 'function') {
        throw new Error(`platform module for "${target.platform}" does not export describe()`);
    }

    const items = describe({ ...target, log });
    items.push({ section: 'properties', entries: platformProperties(target) });
    const file = emitMachineFile({
        filename: options.filename || target.filename,
        outputDir: options.output,
        items,
    });

    log(`Generated: ${file}`);
    return { path: file, kind: target.machine };
}

export {
    CrossError,
    resolveTarget,
    filenameFor,
    hostMachineFor,
    hostPlatform,
    hostArch,
    platformArches,
    idFor,
    parseTargetId,
    targetFromId,
    allTargetIds,
    HOST_TARGETS,
    DARWIN_PLATFORMS,
    PLATFORM_NAMES,
} from './targets.mjs';
export { findNdkRoot } from './platforms/android.mjs';
