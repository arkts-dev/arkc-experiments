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

import fs from 'node:fs';
import path from 'node:path';
import { CrossFile } from '../utils.mjs';
import { CrossError } from './targets.mjs';

/**
 * @typedef {{key: string, value: any}} Entry          — `key = value`
 * @typedef {{comment: string}} CommentEntry           — `# comment` (multi-line split)
 * @typedef {{section: string, entries?: Array<Entry|CommentEntry>}} Section
 *
 * A platform module returns an ordered array of Sections; a top-level
 * `{comment}` item is emitted outside any section.
 */

/**
 * Writes a meson machine file and returns its absolute path.
 *
 * @param {{filename: string, outputDir?: string, items: Array<Section|CommentEntry>}} options
 * @returns {string} absolute path of the written file
 */
export function emitMachineFile({ filename, outputDir = process.cwd(), items }) {
    const dir = path.resolve(outputDir);
    if (/\.ini$/i.test(dir)) {
        throw new CrossError(`--output expects a directory, not a file: ${dir}`,
            'The file name is derived from the platform/arch/sdk — pass the directory that should contain it.');
    }

    fs.mkdirSync(dir, { recursive: true });

    const basename = filename.replace(/\.ini$/, '');
    const crossFile = CrossFile(basename, dir);
    for (const item of items) {
        if (item.comment !== undefined) {
            crossFile.comment(item.comment);
            continue;
        }
        crossFile.section(item.section);
        for (const entry of item.entries || []) {
            if (entry.comment !== undefined) {
                crossFile.comment(entry.comment);
            } else {
                crossFile.property(entry.key, entry.value);
            }
        }
    }
    crossFile.close();
    return crossFile.path;
}
