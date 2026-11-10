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

// Saved screens, on the chat app's pattern (arktsx/chat/lib/chat-storage.ets):
// one file per save under the app's storage directory, a summary list built by
// reading that directory back, and load/delete by file name. A saved screen is
// the `.dealui` source verbatim — not a serialized session — so what Save writes
// is a file the module's own parser reads and any other DEAL UI tool can take.

import { ensureDirSync, existsSync, readFileSync, writeFileSync } from "arktsx.io"
import { getStorageDirectory } from "arktsx.ui"
import { Dir } from "arktsx.libc"
import { parseDealUi } from "../lib/index"

/** One saved screen, as the Load list needs it. */
export interface ScreenSummary {
    /** Name inside the screens directory; the handle Load and Delete take. */
    filename: string
    /** Milliseconds since the epoch, read back out of the file name. */
    timestamp: number
    charCount: int
    /** The file's last view — the demo's root convention. Empty when unreadable. */
    rootView: string
    viewCount: int
}

const SCREEN_PREFIX = "screen-"
const SCREEN_SUFFIX = ".dealui"

/** The save time rides in the file name, so listing needs no sidecar metadata. */
function timestampOf(filename: string): number {
    const digits = filename.substring(SCREEN_PREFIX.length, filename.length - SCREEN_SUFFIX.length)
    const parsed = parseInt(digits)
    // A name that carries no timestamp is not a save we wrote; it sorts last.
    return parsed > 0 ? parsed : 0
}

export class DealUiStorage {
    private readonly screensDir: string

    /**
     * [appName] is the app's own identity, resolved by the framework: the bundle
     * name on Android, the title elsewhere (`resolveAppName`). The directory
     * itself comes from `getStorageDirectory`, so the platform choice is the
     * framework's, exactly as it is for the chat app's chats:
     *
     *   OpenHarmony  /data/storage/el2/base/files/screens   (the app sandbox; the
     *                                                       name is not used)
     *   Android      <EXTERNAL_STORAGE>/Android/data/<appName>/files/screens
     *   iOS          <home>/Documents/<appName>/screens
     *   desktop      $XDG_DATA_HOME|~/.local/share/<appName>/screens
     *
     * `ensureDirSync` creates the parents, so a sandbox whose base directory does
     * not exist yet is made on the first save rather than failing the write.
     */
    constructor(appName: string) {
        this.screensDir = getStorageDirectory(appName) + "/screens"
        console.log(`[DealUiStorage] appName="${appName}", screensDir="${this.screensDir}"`)
    }

    /** Where the saves land. The panel shows it, so the files can be found. */
    directory(): string {
        return this.screensDir
    }

    /**
     * Writes a screen and returns its file name, or "" when there is nothing to
     * save or the write failed — the chat storage's contract, so the caller has
     * one failure to report rather than two.
     */
    saveScreen(source: string): string {
        if (source.trim().length === 0) {
            return ""
        }
        try {
            ensureDirSync(this.screensDir)
        } catch (e) {
            console.error(`[DealUiStorage] Cannot create ${this.screensDir}: ${e}`)
            return ""
        }
        const filename = SCREEN_PREFIX + Date.now().toString() + SCREEN_SUFFIX
        try {
            writeFileSync(this.screensDir + "/" + filename, source)
        } catch (e) {
            console.error(`[DealUiStorage] Failed to save ${filename}: ${e}`)
            return ""
        }
        console.log(`[DealUiStorage] Saved ${source.length} chars to ${filename}`)
        return filename
    }

    /** Newest first. A file that no longer parses is still listed, with what is known of it. */
    listScreens(): ScreenSummary[] {
        if (!existsSync(this.screensDir)) {
            return []
        }
        const result: ScreenSummary[] = []
        try {
            const dir = Dir.opendir(this.screensDir)
            while (true) {
                const name = dir.readdir()
                if (name.length === 0) {
                    break
                }
                if (!name.startsWith(SCREEN_PREFIX) || !name.endsWith(SCREEN_SUFFIX)) {
                    continue
                }
                result.push(this.summarize(name))
            }
            dir.closedir()
        } catch (e) {
            console.error(`[DealUiStorage] Failed to list ${this.screensDir}: ${e}`)
        }
        // Sort by timestamp descending (newest first).
        result.sort((a: ScreenSummary, b: ScreenSummary): int => {
            if (b.timestamp > a.timestamp) return 1
            if (b.timestamp < a.timestamp) return -1
            return 0
        })
        return result
    }

    /**
     * What the row can say about a save without loading it: the module's own
     * parser is the oracle, so a file saved by an older version of the language
     * reports itself as unreadable here rather than on load.
     */
    private summarize(filename: string): ScreenSummary {
        const summary: ScreenSummary = {
            filename: filename,
            timestamp: timestampOf(filename),
            charCount: 0,
            rootView: "",
            viewCount: 0,
        }
        try {
            const content = readFileSync(this.screensDir + "/" + filename)
            summary.charCount = content.length
            const program = parseDealUi(content)
            summary.viewCount = program.views.length
            // Root views are conventionally the last declaration in the file.
            if (program.views.length > 0) {
                summary.rootView = program.views[program.views.length - 1].name
            }
        } catch (e) {
            console.error(`[DealUiStorage] Failed to read ${filename}: ${e}`)
            summary.rootView = "unreadable"
        }
        return summary
    }

    /** Throws when the file is gone or unreadable; the caller reports the message. */
    loadScreen(filename: string): string {
        return readFileSync(this.screensDir + "/" + filename)
    }

    /**
     * Deletes a save, and answers whether the file is gone. `unlink` is a libc
     * call: it returns non-zero on failure rather than throwing, so ignoring the
     * result logs a success that did not happen and leaves the row in the list
     * with nothing said.
     */
    deleteScreen(filename: string): boolean {
        try {
            const result = Dir.unlink(this.screensDir + "/" + filename)
            if (result !== 0) {
                console.error(`[DealUiStorage] Could not delete ${filename} (unlink returned ${result})`)
                return false
            }
            console.log(`[DealUiStorage] Deleted ${filename}`)
            return true
        } catch (e) {
            console.error(`[DealUiStorage] Failed to delete ${filename}: ${e}`)
            return false
        }
    }
}
