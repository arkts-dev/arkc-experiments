/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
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

import { Dir } from "arktsx.libc"

// stat mode bits: S_IFMT = 0o170000, S_IFDIR = 0o40000
const S_IFMT = 0o170000
const S_IFDIR = 0o40000

function isDirectory(path: string): boolean {
    // Use lstat to avoid following symlinks outside the intended directory tree
    const st = Dir.lstat(path)
    if (st.ino === 0) return false
    if ((st.mode & S_IFMT) !== S_IFDIR) return false
    return true
}

// TODO: case-sensitive matching silently ignores .JSON/.Json/.DAT variants.
// On Linux this is consistent with sweep.sh find -name and copy:resources filter.
// Revisit if cross-platform (Windows/macOS case-insensitive) support is needed.
function endsWithSupportedExtension(name: string): boolean {
    const n: int = name.length
    return (n >= 5 && name.substring(n - 5) === ".json") ||
           (n >= 6 && name.substring(n - 6) === ".jsonl") ||
           (n >= 4 && name.substring(n - 4) === ".dat")
}

function joinPath(dir: string, name: string): string {
    if (dir.length === 0) return name
    if (dir.charCodeAt(dir.length - 1) === 47) return dir + name // '/'
    return dir + "/" + name
}

/** Recursively collect every supported A2UI case file (`.json`, `.jsonl`, `.dat`) under `rootDir`, sorted lexicographically. */
export function walkJsonFiles(rootDir: string): string[] {
    const out: string[] = []
    walk(rootDir, out)
    out.sort()
    return out
}

function walk(dir: string, out: string[]): void {
    let d: Dir
    try {
        d = Dir.opendir(dir)
    } catch (_e) {
        return
    }
    while (true) {
        let name: string
        try {
            name = d.readdir()
        } catch (_e) {
            break
        }
        if (name.length === 0) break
        if (name === "." || name === "..") continue
        const full = joinPath(dir, name)
        if (isDirectory(full)) {
            walk(full, out)
        } else if (endsWithSupportedExtension(name)) {
            out.push(full)
        }
    }
    try {
        d.closedir()
    } catch (_e) {
        // ignore
    }
}

