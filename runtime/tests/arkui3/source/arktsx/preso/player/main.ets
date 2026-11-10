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

import { memo } from "arkui.incremental.runtime.annotations"
import { rememberMutableState } from "arkui.incremental.runtime"
import { ApplicationContext, ApplicationOptions, DataLoader, RunApplication } from "arktsx.ui"
import { getArgv } from "arktsx.cli"
import { registerGav1Backend } from "arktsx.video-codec-gav1"
import { DeckPlayer, loadPresoFile, PresoDeck, presoRunOptions, runDeckCli } from "../lib/index"
import { PresoFilePicker } from "./filePicker"

/** The `.preso` path and the argv with that token removed. */
class PresoInvocation {
    path: string | undefined
    rest: string[]

    constructor(path: string | undefined, rest: string[]) {
        this.path = path
        this.rest = rest
    }
}

/**
 * Locates the `.preso` file in the process argv — either `--preso <path>` or a
 * bare `.preso`-suffixed positional — and returns it alongside the argv with
 * that token stripped so the deck's CLI flags parse cleanly.
 */
function extractPreso(argv: string[]): PresoInvocation {
    for (let i = 0; i < argv.length; i++) {
        if (argv[i] === "--preso" && i + 1 < argv.length) {
            return new PresoInvocation(argv[i + 1], removeAt(argv, i, 2))
        }
    }
    for (let i = 0; i < argv.length; i++) {
        if (argv[i].endsWith(".preso")) {
            return new PresoInvocation(argv[i], removeAt(argv, i, 1))
        }
    }
    return new PresoInvocation(undefined, argv)
}

function removeAt(argv: string[], start: int, count: int): string[] {
    const rest: string[] = []
    for (let i = 0; i < argv.length; i++) {
        if (i < start || i >= start + count) {
            rest.push(argv[i])
        }
    }
    return rest
}

/**
 * Interactive player shell: shows the `.preso` file browser until one is
 * picked, then hands the loaded deck to [DeckPlayer] in the same window.
 */
@memo
function PresoPlayerApp(): void {
    const deckState = rememberMutableState<PresoDeck | undefined>(undefined)
    if (deckState.value === undefined) {
        PresoFilePicker((path: string): void => {
            const bundle = loadPresoFile(path)
            // App init already ran (we're in a live picker), so setting the
            // asset root here sticks — bundled media resolves to the unpack dir.
            DataLoader.setAssetRoot(bundle.workDir)
            deckState.value = bundle.deck
        })
    } else {
        DeckPlayer({ deck: deckState.value! })
    }
}

export function main(): void {
    // The player ships the AV1/MP3 codec so any .preso deck can play bundled
    // media; a deck's getPresentation() stays codec-free.
    registerGav1Backend()
    const invocation = extractPreso(getArgv())
    if (invocation.path !== undefined) {
        // CLI param: load the deck and dispatch (interactive or export).
        const bundle = loadPresoFile(invocation.path!)
        runDeckCli(bundle.deck, presoRunOptions(bundle, bundle.options), invocation.rest)
        return
    }
    // No CLI param: open the interactive file-picker app.
    const options: ApplicationOptions = {
        appTitle: "preso",
        frameWidth: 1280,
        frameHeight: 720,
    }
    RunApplication((_appContext: ApplicationContext): void => {
        PresoPlayerApp()
    }, options)
}
