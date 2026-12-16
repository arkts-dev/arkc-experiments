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

// Checkpoints: every version of an app that built itself, kept.
//
// A program that rewrites itself on request needs a way back — not because the
// model is unreliable in the abstract, but because the failure mode is "the
// screen you were using is now something else". So each accepted build is
// written down before it is shown, an attempt that fails to render is recorded
// as rejected rather than installed, and moving between versions is a pointer,
// never a deletion: rolling back and forward again has to be free.

import { ensureDirSync, existsSync, readFileSync, writeFileSync } from "arktsx.io"
import { getStorageDirectory } from "arktsx.ui"
import { parseDealUi } from "./index"

/** One version of the app: what was asked, what came back, and whether it ran. */
const EMPTY_FIELDS: string[] = []

export class Checkpoint {
    readonly version: int
    readonly prompt: string
    readonly source: string
    readonly status: string
    readonly at: double

    constructor(version: int, prompt: string, source: string, status: string, at: double) {
        this.version = version
        this.prompt = prompt
        this.source = source
        this.status = status
        this.at = at
    }

    /** An attempt that never became the app. Kept, but not navigable. */
    usable(): boolean {
        return !this.status.startsWith("rejected")
    }

    label(): string {
        const trimmed = this.prompt.trim()
        return trimmed.length === 0 ? "(no prompt)" : trimmed
    }
}

export class PlaygroundVersions {
    private readonly directory: string
    private readonly versionList: Checkpoint[] = []

    /**
     * [appName] is the app's own identity, resolved by the framework — the same
     * arrangement as the saved screens, so both live under one storage root.
     */
    constructor(appName: string) {
        this.directory = getStorageDirectory(appName) + "/playground"
        this.reload()
    }

    directoryPath(): string {
        return this.directory
    }

    /** Newest first: what a version list wants, and what "latest" means. */
    all(): Checkpoint[] {
        const reversed: Checkpoint[] = []
        for (let i = this.versionList.length - 1; i >= 0; i--) {
            reversed.push(this.versionList[i])
        }
        return reversed
    }

    usable(): Checkpoint[] {
        const list: Checkpoint[] = []
        for (const checkpoint of this.all()) {
            if (checkpoint.usable()) list.push(checkpoint)
        }
        return list
    }

    count(): int {
        return this.versionList.length
    }

    at(version: int): Checkpoint | undefined {
        for (const checkpoint of this.versionList) {
            if (checkpoint.version === version) return checkpoint
        }
        return undefined
    }

    latest(): Checkpoint | undefined {
        const list = this.usable()
        return list.length === 0 ? undefined : list[0]
    }

    /**
     * The version before [version] among the usable ones — what a Rollback
     * button moves to. Nothing to move to returns undefined, and the caller says
     * so rather than doing nothing.
     */
    previous(version: int): Checkpoint | undefined {
        const list = this.usable()
        for (let i = 0; i < list.length; i++) {
            if (list[i].version === version) {
                return i + 1 < list.length ? list[i + 1] : undefined
            }
        }
        return list.length > 0 ? list[0] : undefined
    }

    /** The version after [version] — a rollback is reversible. */
    next(version: int): Checkpoint | undefined {
        const list = this.usable()
        for (let i = 0; i < list.length; i++) {
            if (list[i].version === version) {
                return i > 0 ? list[i - 1] : undefined
            }
        }
        return undefined
    }

    /**
     * Record a build. [status] starts with "rejected" when the source never
     * rendered: it is kept for the record, and excluded from navigation.
     */
    save(prompt: string, source: string, status: string): Checkpoint {
        const version = this.versionList.length + 1
        const checkpoint = new Checkpoint(version, prompt, source, status, Date.now().toDouble())
        this.versionList.push(checkpoint)
        this.persist(checkpoint)
        return checkpoint
    }

    /** Everything, oldest first, rebuilt from disk. */
    private reload(): void {
        if (!existsSync(this.directory)) {
            return
        }
        let version = 1
        while (true) {
            const source = this.readText(`${this.directory}/${version}.dealui`)
            if (source === undefined) {
                return
            }
            const meta = this.readText(`${this.directory}/${version}.meta`)
            const fields: string[] = meta === undefined ? EMPTY_FIELDS : meta.split("\n")
            const prompt = fields.length > 0 ? decodeField(fields[0]) : ""
            const status = fields.length > 1 ? decodeField(fields[1]) : "unknown"
            const at = fields.length > 2 ? Double.parseFloat(fields[2]) : 0.0
            this.versionList.push(new Checkpoint(version, prompt, source, status, at))
            version = version + 1
        }
    }

    private persist(checkpoint: Checkpoint): void {
        try {
            ensureDirSync(this.directory)
        } catch (e) {
            console.error(`[playground] cannot create ${this.directory}: ${e}`)
            return
        }
        const base = `${this.directory}/${checkpoint.version}`
        try {
            writeFileSync(base + ".dealui", checkpoint.source)
            // Two fields and a timestamp, one per line, with the newlines inside
            // a prompt or a status escaped — a prompt is free text and will
            // contain them.
            writeFileSync(base + ".meta",
                encodeField(checkpoint.prompt) + "\n" + encodeField(checkpoint.status) + "\n" + checkpoint.at.toString())
        } catch (e) {
            console.error(`[playground] cannot write version ${checkpoint.version}: ${e}`)
        }
    }

    private readText(path: string): string | undefined {
        try {
            return existsSync(path) ? readFileSync(path) : undefined
        } catch (e) {
            console.error(`[playground] cannot read ${path}: ${e}`)
            return undefined
        }
    }
}

/** One line, so newlines and backslashes must be spelled. */
function encodeField(text: string): string {
    let encoded = ""
    for (let i = 0; i < text.length; i++) {
        const c = text.substring(i, i + 1)
        if (c === "\\") encoded += "\\\\"
        else if (c === "\n") encoded += "\\n"
        else if (c === "\r") encoded += "\\r"
        else encoded += c
    }
    return encoded
}

function decodeField(text: string): string {
    let decoded = ""
    let i = 0
    while (i < text.length) {
        const c = text.substring(i, i + 1)
        if (c === "\\" && i + 1 < text.length) {
            const escaped = text.substring(i + 1, i + 2)
            if (escaped === "n") decoded += "\n"
            else if (escaped === "r") decoded += "\r"
            else if (escaped === "\\") decoded += "\\"
            else decoded += escaped
            i = i + 2
            continue
        }
        decoded += c
        i = i + 1
    }
    return decoded
}

/**
 * Why a generated source is not a version the app can be: "" when it parses,
 * otherwise the message to hand back to the model.
 */
export function sourceProblem(source: string): string {
    if (source.trim().length === 0) {
        return "the model returned nothing"
    }
    try {
        const program = parseDealUi(source)
        if (program.views.length === 0) {
            return "the file declares no views"
        }
        return ""
    } catch (error) {
        return `${error}`
    }
}
