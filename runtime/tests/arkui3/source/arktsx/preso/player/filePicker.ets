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

import { memo, memo_skip } from "arkui.incremental.runtime.annotations"
import { rememberMutableState, RepeatByArray } from "arkui.incremental.runtime"
import {
    Alignment,
    AmbientTheme,
    Color,
    Column,
    Container,
    RoundedCorners,
    Row,
    ScrollableColumn,
    SizePolicy,
    Text,
    TextStyle,
    indents,
} from "arktsx.ui"
import { Dir, Libc, LibcNativeModule } from "arktsx.libc"
import { pointer, nullptr } from "@koalaui/interop"

// POSIX file-type bits from stat.h
const S_IFMT: int = 0o170000
const S_IFDIR: int = 0o040000

class FileEntry {
    name: string
    isDir: boolean
    constructor(name: string, isDir: boolean) {
        this.name = name
        this.isDir = isDir
    }
}

function scanDirectory(path: string): FileEntry[] {
    const result: FileEntry[] = []
    // Bypass Dir.opendir(): its generated wrapper force-creates a Finalizable
    // and throws on a nullptr handle. Call the native binding directly so a
    // missing directory is a checked error instead.
    const handle: pointer = LibcNativeModule._Dir_Opendir(path)
    if (handle === nullptr) {
        throw new Error("Cannot read directory: " + path + " — " + Libc.strerror_current())
    }
    try {
        while (true) {
            const name = LibcNativeModule._Dir_Readdir(handle)
            if (name.length === 0) break
            if (name === "." || name === "..") continue
            if (name.startsWith(".")) continue
            try {
                const stat = Dir.stat(path + "/" + name)
                if (stat.ino === 0) continue
                if ((stat.mode & S_IFMT) === S_IFDIR) {
                    result.push(new FileEntry(name, true))
                } else if (name.endsWith(".preso")) {
                    result.push(new FileEntry(name, false))
                }
            } catch (unstattableEntry) {
                // dangling symlink or unreadable entry — skip it, keep listing
                continue
            }
        }
    } finally {
        LibcNativeModule._Dir_Closedir(handle)
    }
    result.sort((a: FileEntry, b: FileEntry): int => {
        if (a.isDir && !b.isDir) return -1
        if (!a.isDir && b.isDir) return 1
        const aName = a.name.toLowerCase()
        const bName = b.name.toLowerCase()
        if (aName < bName) return -1
        if (aName > bName) return 1
        return 0
    })
    return result
}

function initialDir(): string {
    const home = Libc.getenv("HOME")
    if (home.length > 0) return home
    return "/"
}

function parentDir(path: string): string {
    let dir = path
    if (dir.endsWith("/") && dir.length > 1) {
        dir = dir.substring(0, dir.length - 1)
    }
    const slashIndex = dir.lastIndexOf("/")
    if (slashIndex <= 0) return "/"
    return dir.substring(0, slashIndex)
}

/**
 * Inline `.preso` file browser: navigate directories, open a presentation with
 * a single click. Modeled on the solveme app's image picker, filtered to
 * `.preso` files.
 */
@memo
export function PresoFilePicker(
    @memo_skip
    onPick: (path: string) => void,
): void {
    const theme = AmbientTheme()
    const currentDir = rememberMutableState(initialDir())
    const entries = rememberMutableState<FileEntry[]>((): FileEntry[] => scanDirectory(initialDir()))

    const navigate = (dir: string): void => {
        currentDir.value = dir
        entries.value = scanDirectory(dir)
    }

    const fg = theme.colors.foreground
    const base = theme.colors.base

    Column({
        widthPolicy: SizePolicy.Stretched,
        heightPolicy: SizePolicy.Stretched,
        contentGap: 12,
        color: Color.Transparent,
        padding: indents(24, 24, 24, 24),
    }) {
        Text("Open a presentation", { fontSize: 22, color: fg.level1 } as TextStyle)

        Row({
            widthPolicy: SizePolicy.Stretched,
            height: 36,
            contentGap: 8,
            color: Color.Transparent,
        }) {
            Container({
                width: 64,
                height: 36,
                alignment: Alignment.Center,
                corners: RoundedCorners.dp(8),
                color: base.primary,
                onClick: (): void => { navigate(parentDir(currentDir.value)) },
            }) {
                Text("Up", { fontSize: 13, color: Color.White } as TextStyle)
            }
            Container({
                width: 64,
                height: 36,
                alignment: Alignment.Center,
                corners: RoundedCorners.dp(8),
                color: fg.level1.withAlpha(10),
                onClick: (): void => { navigate(initialDir()) },
            }) {
                Text("Home", { fontSize: 13, color: fg.level2 } as TextStyle)
            }
            Container({
                widthPolicy: SizePolicy.Stretched,
                height: 36,
                corners: RoundedCorners.dp(8),
                color: fg.level1.withAlpha(8),
                padding: indents(12, 0),
                alignment: Alignment.StartCenter,
            }) {
                Text(currentDir.value, { fontSize: 12, color: fg.level3 } as TextStyle)
            }
        }

        Container({
            widthPolicy: SizePolicy.Stretched,
            flowWeight: 1,
            color: fg.level1.withAlpha(6),
            corners: RoundedCorners.dp(8),
            padding: indents(6, 6),
        }) {
            if (entries.value.length === 0) {
                Container({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    alignment: Alignment.Center,
                    color: Color.Transparent,
                }) {
                    Text("No .preso files here", { fontSize: 14, color: fg.level3 } as TextStyle)
                }
            } else {
                ScrollableColumn({
                    widthPolicy: SizePolicy.Stretched,
                    heightPolicy: SizePolicy.Stretched,
                    contentAlignment: Alignment.StartCenter,
                    color: Color.Transparent,
                }, () => {
                    RepeatByArray<FileEntry>(
                        entries.value,
                        (entry: FileEntry, i: int): int => i,
                        (entry: FileEntry): void => {
                            Container({
                                widthPolicy: SizePolicy.Stretched,
                                height: 38,
                                color: Color.Transparent,
                                corners: RoundedCorners.dp(6),
                                padding: indents(12, 6),
                                onClick: (): void => {
                                    if (entry.isDir) {
                                        navigate(currentDir.value + "/" + entry.name)
                                    } else {
                                        onPick(currentDir.value + "/" + entry.name)
                                    }
                                },
                            }) {
                                Row({
                                    widthPolicy: SizePolicy.Stretched,
                                    heightPolicy: SizePolicy.Stretched,
                                    contentAlignment: Alignment.StartCenter,
                                    contentGap: 8,
                                    color: Color.Transparent,
                                }) {
                                    Text(entry.isDir ? "▶" : "■", {
                                        fontSize: 11,
                                        color: entry.isDir ? base.primary : theme.colors.special.success,
                                    } as TextStyle)
                                    Text(entry.isDir ? entry.name + "/" : entry.name, {
                                        fontSize: 14,
                                        color: fg.level1,
                                    } as TextStyle)
                                }
                            }
                        })
                })
            }
        }
    }
}
