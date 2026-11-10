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

import { getArgv, Cli } from "arktsx.cli"
import {
    PRESO_CONTRACT_VERSION,
    PRESO_ENTRY_METHOD,
    PRESO_FORMAT_VERSION,
    PresoManifest,
    loadPresoFile,
    writePreso,
} from "../lib/index"

function splitComma(value: string): string[] {
    const result: string[] = []
    const parts = value.split(",")
    for (let i = 0; i < parts.length; i++) {
        const part = parts[i]
        if (part.length > 0) {
            result.push(part)
        }
    }
    return result
}

/**
 * The creator: packs a compiled deck `.abc` (+ optional assets) into a `.preso`
 * and checks its invariants — the archive has the expected format/contract, the
 * entry class resolves, and `getPresentation()` returns a non-empty deck.
 */
export function main(): void {
    const argv = getArgv()
    const cli = new Cli("preso-creator")
        .description("Pack a compiled deck .abc (+ assets) into a .preso and validate its invariants")
        .stringOption("deck", "", "Path to the compiled deck .abc", "")
        .stringOption("out", "", "Output .preso path", "")
        .stringOption("title", "", "Presentation title", "")
        .stringOption("entry-class", "", "Deck entry class (e.g. arktsx.preso.demo.main.ETSGLOBAL)", "")
        .stringOption("entry-method", "", "Deck entry method", PRESO_ENTRY_METHOD)
        .stringOption("assets-dir", "", "Directory holding the deck assets", "")
        .stringOption("assets", "", "Comma-separated asset entry names under --assets-dir", "")
    const result = cli.parse(argv)
    if (result.error !== undefined) {
        return
    }
    const deckPath = result.args.getString("deck") ?? ""
    const outPath = result.args.getString("out") ?? ""
    const entryClass = result.args.getString("entry-class") ?? ""
    if (deckPath.length === 0 || outPath.length === 0 || entryClass.length === 0) {
        console.error("preso-creator: --deck, --out and --entry-class are required")
        return
    }
    const manifest: PresoManifest = {
        format: PRESO_FORMAT_VERSION,
        contract: PRESO_CONTRACT_VERSION,
        title: result.args.getString("title") ?? "",
        abc: "deck.abc",
        entryClass: entryClass,
        entryMethod: result.args.getString("entry-method") ?? PRESO_ENTRY_METHOD,
    }
    const assetsValue = result.args.getString("assets") ?? ""
    if (assetsValue.length > 0) {
        manifest.assets = splitComma(assetsValue)
    }
    const assetsDir = result.args.getString("assets-dir") ?? ""
    writePreso(outPath, manifest, deckPath, assetsDir.length > 0 ? assetsDir : undefined)

    // Invariant check: reload the produced archive and confirm the deck loads.
    const bundle = loadPresoFile(outPath)
    if (bundle.deck.slideCount <= 0) {
        console.error("preso-creator: invariant violated — deck has no slides")
        return
    }
    console.log(`[preso-creator] ${outPath}: "${bundle.manifest.title}" · ${bundle.deck.slideCount} slides · contract ${bundle.manifest.contract}`)
}
