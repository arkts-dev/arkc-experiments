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

import * as path from "path";

/**
 * Validate an arkts.yml `assets:` entry: it must name a path inside the
 * project's assets/ directory. Rejects absolute paths, ".." segments, and
 * backslashes — `path.join(assetsRoot, entry)` would otherwise resolve
 * outside the project (its files end up inside the shipped platform
 * package), and the entry string doubles as the packaged member name.
 */
export function validateAsset(entry: string): string {
    const normalized = entry.replace(/\/+$/, "");
    if (normalized.length === 0
        || path.isAbsolute(normalized)
        || normalized.includes("\\")
        || normalized.split("/").includes("..")) {
        throw new Error(`invalid assets entry "${entry}" in arkts.yml: must be a relative path under assets/ without ".." segments`);
    }
    return normalized;
}
