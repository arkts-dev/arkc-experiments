#!/usr/bin/env node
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
 * Meson machine-file generator — CLI entry point.
 *
 * The implementation lives in ./cross/. This file only wires the CLI up and
 * re-exports the API, so it can be used both ways:
 *
 *   CLI:    node scripts/generate-cross.mjs --platform ohos --output .
 *           (prints the absolute path of the generated file to stdout)
 *   module: import { generateCrossFile } from './scripts/generate-cross.mjs'
 *           const { path, kind } = generateCrossFile({ platform: 'ohos', output: '.' })
 *
 * `kind` is 'native' for a linux target on this host's own architecture (the
 * file belongs to meson's --native-file) and 'cross' for everything else.
 */

import fs from 'node:fs';
import path from 'node:path';
import url from 'node:url';

import { runCli } from './cross/cli.mjs';

export {
    generateCrossFile,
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
    findNdkRoot,
} from './cross/index.mjs';

/** Symlink-safe absolute path (a linked entry point must still run the CLI). */
function canonical(file) {
    try {
        return fs.realpathSync(file);
    } catch {
        return path.resolve(file);
    }
}

const invokedDirectly = process.argv[1] !== undefined
    && canonical(process.argv[1]) === canonical(url.fileURLToPath(import.meta.url));

if (invokedDirectly) {
    runCli();
}
