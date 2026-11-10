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
 * Emscripten (wasm32) machine files.
 *
 * The emscripten toolchain is invoked through the emsdk wrappers, which carry
 * all the target information themselves.
 */

import path from 'node:path';
import { CrossError, hostMachineFor, hostMachineSection } from '../targets.mjs';

export function describe({ log }) {
    let emcc = 'emcc';
    let empp = 'em++';
    let emar = 'emar';

    if (process.platform === 'win32') {
        const emsdk = process.env.EMSDK;
        if (!emsdk) {
            throw new CrossError('EMSDK is not set.', 'Set EMSDK=<path to emsdk>.');
        }
        const prefix = path.join(emsdk, 'upstream', 'emscripten');
        log(`EMSDK: ${prefix}`);
        emcc = path.join(prefix, 'emcc.bat');
        empp = path.join(prefix, 'em++.bat');
        emar = path.join(prefix, 'emar.bat');
    }

    const hostMachine = hostMachineFor({ platform: 'wasm', arch: 'wasm32' });

    return [
        {
            section: 'binaries',
            entries: [
                { key: 'c', value: emcc },
                { key: 'cpp', value: empp },
                { key: 'ar', value: emar },
            ],
        },
        hostMachineSection(hostMachine),
    ];
}
