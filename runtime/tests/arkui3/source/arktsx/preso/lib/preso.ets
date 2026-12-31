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

import { InMemoryAbcLinker } from "arkruntime";

import { safeEntryName, ZipReader, ZipWriter } from "arktsx.compress"
import { ApplicationContext, ApplicationControl, DataLoader } from "arktsx.ui"
import { DirectBuffer, ensureDirSync, readFileBinarySync, Process, writeBinarySync } from "arktsx.io"
import { Libc } from "arktsx.libc"
import { OutI32 } from "arktsx.utils"
import { PresoDeck } from "./deck"
import { RunPresentation, PresentationOptions } from "./run"

/**
 * The `.preso` container: a ZIP holding a compiled deck's `deck.abc`, a
 * `preso.json` manifest, and the deck's assets. The player unpacks it, loads
 * `deck.abc` through the stdlib `AbcRuntimeLinker` (resolving the deck's
 * `arktsx.preso`/`arktsx.ui` references from the player's boot linker), and
 * reflectively invokes the deck's entry factory. Stability contract: the
 * manifest carries a `contract` version; a player rejects anything else.
 */

export const PRESO_FORMAT_VERSION: int = 1
// Contract 2 uses class fields and constructors in place of interface accessors.
export const PRESO_CONTRACT_VERSION: int = 2

/** Default manifest entry method: the deck factory the player invokes. */
export const PRESO_ENTRY_METHOD: string = "getPresentation"

/** Optional entry method returning the deck's [PresentationOptions] (theme, transition, …). */
export const PRESO_OPTIONS_METHOD: string = "getPresentationOptions"

export interface PresoManifest {
    format: int
    contract: int
    title: string
    /** Zip entry name holding the deck bytecode. */
    abc: string
    /** Fully-qualified module holding the entry method, e.g. `arktsx.preso.demo.main`. */
    entryClass: string
    /** Static method on [entryClass] returning a `PresoDeck`. */
    entryMethod: string
    /** Zip entry names the player extracts to the asset root; anything else stays inert. */
    // @SuppressWarnings("optional-interface-property")
    assets?: string[]
}

/** The result of loading a `.preso`: its manifest, deck, and optional presentation options. */
export class PresoBundle {
    readonly manifest: PresoManifest
    readonly deck: PresoDeck
    /** The deck's own presentation options (theme, transition, …), when it declares them. */
    readonly options: PresentationOptions | undefined
    /** Directory the `.preso` was unpacked to — the bundled media's asset root. */
    workDir: string

    constructor(manifest: PresoManifest, deck: PresoDeck, options: PresentationOptions | undefined = undefined) {
        this.manifest = manifest
        this.deck = deck
        this.options = options
        this.workDir = ""
    }
}

function defaultManifest(): PresoManifest {
    return {
        format: PRESO_FORMAT_VERSION,
        contract: PRESO_CONTRACT_VERSION,
        title: "",
        abc: "deck.abc",
        entryClass: "",
        entryMethod: PRESO_ENTRY_METHOD,
    }
}

// ---------------------------------------------------------------------------
// Manifest (de)serialization
// ---------------------------------------------------------------------------

function manifestToJson(manifest: PresoManifest): jsonx.JsonElement {
    const root = new jsonx.JsonElement()
    root.setElement("format", jsonx.JsonElement.createInteger(manifest.format))
    root.setElement("contract", jsonx.JsonElement.createInteger(manifest.contract))
    root.setElement("title", jsonx.JsonElement.createString(manifest.title))
    root.setElement("abc", jsonx.JsonElement.createString(manifest.abc))
    root.setElement("entryClass", jsonx.JsonElement.createString(manifest.entryClass))
    root.setElement("entryMethod", jsonx.JsonElement.createString(manifest.entryMethod))
    const assetNames: string[] = manifest.assets ?? []
    const assetElements: jsonx.JsonElement[] = []
    for (let i = 0; i < assetNames.length; i++) {
        assetElements.push(jsonx.JsonElement.createString(assetNames[i]))
    }
    root.setElement("assets", jsonx.JsonElement.createArray(assetElements))
    return root
}

function manifestFromJson(root: jsonx.JsonElement): PresoManifest {
    const manifest = defaultManifest()
    manifest.format = root.tryGetInteger("format", PRESO_FORMAT_VERSION)
    manifest.contract = root.tryGetInteger("contract", 0)
    manifest.title = root.tryGetString("title", "")
    manifest.abc = root.tryGetString("abc", "deck.abc")
    manifest.entryClass = root.tryGetString("entryClass", "")
    manifest.entryMethod = root.tryGetString("entryMethod", PRESO_ENTRY_METHOD)
    const assetElements = root.tryGetArray("assets")
    // @SuppressWarnings("constant-condition")
    if (assetElements !== undefined) {
        const names: string[] = []
        for (let i = 0; i < assetElements.length; i++) {
            const name = assetElements[i].tryAsString()
            if (name !== undefined) {
                names.push(name)
            }
        }
        manifest.assets = names
    }
    return manifest
}

function validateManifest(manifest: PresoManifest): void {
    if (manifest.format != PRESO_FORMAT_VERSION) {
        throw new Error(`unsupported .preso format ${manifest.format} (this player supports ${PRESO_FORMAT_VERSION})`)
    }
    if (manifest.contract != PRESO_CONTRACT_VERSION) {
        throw new Error(`.preso contract ${manifest.contract} does not match this player's contract ${PRESO_CONTRACT_VERSION} — rebuild the deck with a matching toolchain`)
    }
    if (manifest.entryClass.length === 0) {
        throw new Error(".preso manifest is missing entryClass")
    }
    if (manifest.entryMethod.length === 0) {
        throw new Error(".preso manifest is missing entryMethod")
    }
}

// ---------------------------------------------------------------------------
// Writing
// ---------------------------------------------------------------------------

/**
 * Packs a compiled deck `.abc` (plus optional assets) into a `.preso` ZIP.
 * `assetsRoot` is the on-disk directory whose files are referenced by
 * `manifest.assets` (entry names are stored verbatim as archive paths).
 */
export function writePreso(path: string, manifest: PresoManifest, deckAbcPath: string, assetsRoot?: string): void {
    validateManifest(manifest)
    const abcBuffer = readFileBinarySync(deckAbcPath)
    const writer = ZipWriter.toMemory()
    writer.addText("preso.json", JSON.stringifyJsonElement(manifestToJson(manifest)))
    writer.addStored(manifest.abc, abcBuffer)
    const assetNames: string[] = manifest.assets ?? []
    const root = assetsRoot ?? "."
    // addStored defers copying each buffer until finish(), so every source
    // buffer must outlive that call — close them only after the archive is built.
    const assetBuffers: DirectBuffer[] = []
    for (let i = 0; i < assetNames.length; i++) {
        const asset = assetNames[i]
        const assetBuffer = readFileBinarySync(root + "/" + asset)
        writer.addStored(asset, assetBuffer)
        assetBuffers.push(assetBuffer)
    }
    writer.finish()
    const out = writer.toBuffer()
    writeBinarySync(path, out, out.length())
    out.close()
    abcBuffer.close()
    for (let i = 0; i < assetBuffers.length; i++) {
        assetBuffers[i].close()
    }
}

// ---------------------------------------------------------------------------
// Loading
// ---------------------------------------------------------------------------

/** Environment lookup that treats unset/absent as empty rather than throwing. */
function envOrEmpty(name: string): string {
    try {
        const value = Libc.getenv(name)
        // @SuppressWarnings("constant-condition")
        return value === undefined ? "" : value.toString()
    } catch (unsetVariable) {
        // getenv can fail on platforms without the variable — not an error here
        return ""
    }
}

/** Per-user base for extracted `.preso` contents (never world-shared /tmp). */
function presoCacheBase(): string {
    // A shared /tmp base lets a co-user pre-create symlinked directories at
    // sprayable pid+ms paths and have extraction writes land wherever the
    // links point. Under the user's own runtime/cache tree that race has no
    // second participant. Still not mkdtemp/O_EXCL (the io API has none), but
    // the multi-user attack surface is gone.
    const runtimeDir = envOrEmpty("XDG_RUNTIME_DIR")
    if (runtimeDir.length > 0) return runtimeDir + "/preso"
    const home = envOrEmpty("HOME")
    if (home.length > 0) return home + "/.cache/preso"
    return "/tmp/preso"
}

/** Fresh per-process work dir for extracted `.preso` contents. */
function presoWorkDir(): string {
    const base = presoCacheBase()
    ensureDirSync(base)
    const dir = `${base}/deck-${Process.current().getPID().toString()}-${Date.now().toString()}`
    ensureDirSync(dir)
    return dir
}

function isAsset(assets: Array<string>, name: string): boolean {
    for (let i = 0; i < assets.length; i++) {
        if (assets[i] === name) return true
    }
    return false
}

function writeEntry(dir: string, name: string, data: DirectBuffer): void {
    const destination = dir + "/" + name
    const lastSlash = destination.lastIndexOf("/")
    if (lastSlash > 0) {
        ensureDirSync(destination.substring(0, lastSlash))
    }
    writeBinarySync(destination, data, data.length())
}

/**
 * Unpacks a `.preso`: the manifest and deck bytecode are read from the archive
 * in memory, while only the asset entries are extracted to disk (they feed the
 * file-path video/audio and the asset-root image lookup).
 */
export function loadPresoFile(path: string): PresoBundle {
    const zipBuffer = readFileBinarySync(path)
    const reader = new ZipReader(zipBuffer)
    const workDir = presoWorkDir()
    try {
        const manifest = readManifest(reader)
        validateManifest(manifest)
        const assets: string[] = manifest.assets ?? []
        const entries = reader.entries()
        for (let i = 0; i < entries.length; i++) {
            const entry = entries[i]
            // Only unpack manifest-declared assets, and route every name through
            // safeEntryName so a `../` entry cannot escape the work dir (Zip Slip).
            if (!isAsset(assets, entry.name)) {
                continue
            }
            const data = reader.extract(entry)
            writeEntry(workDir, safeEntryName(entry.name), data)
            data.close()
        }
        const abcBuffer = reader.extractByName(manifest.abc)
        if (abcBuffer === undefined) {
            throw new Error(`.preso is missing ${manifest.abc}`)
        }
        const bundle = loadPresentationFromAbc(abcBuffer, manifest)
        abcBuffer.close()
        bundle.workDir = workDir
        return bundle
    } finally {
        zipBuffer.close()
    }
}

function readManifest(reader: ZipReader): PresoManifest {
    const buffer = reader.extractByName("preso.json")
    if (buffer === undefined) {
        throw new Error(".preso is missing preso.json — not a valid presentation archive")
    }
    const used = new OutI32()
    const text = buffer.decodeToString(0, buffer.length(), used)
    buffer.close()
    return manifestFromJson(JSON.parseJsonElement(text))
}

/**
 * Loads a compiled deck `.abc` and reflectively invokes its entry factory to
 * obtain the `PresoDeck`. The deck's references to `arktsx.preso`/`arktsx.ui`
 * resolve through the boot linker (the player's already-loaded framework).
 */
export function loadDeckFromAbc(abcPath: string, manifest: PresoManifest): PresoDeck {
    const bytes = readFileBinarySync(abcPath)
    const deck = loadPresentationFromAbc(bytes, manifest).deck
    bytes.close()
    return deck
}

/** Loads the deck and, when present, the deck's own [PresentationOptions]. */
function loadPresentationFromAbc(abcBytes: DirectBuffer, manifest: PresoManifest): PresoBundle {
    const linker = new InMemoryAbcLinker(undefined, [abcBytes.toByteArray()])
    const entryClass = linker.loadClass(manifest.entryClass, true)
    const entryMethod = entryClass.getStaticMethod(manifest.entryMethod)
    if (entryMethod === undefined) {
        throw new Error(`entry method "${manifest.entryMethod}" not found on ${manifest.entryClass}`)
    }
    // invoke() returns Any; the deck's factory returns a boot-linker PresoDeck.
    const deck = entryMethod.invoke() as PresoDeck
    if (deck.slideCount <= 0) {
        throw new Error(`deck "${manifest.title}" has no slides`)
    }
    // The deck may declare its own theme/transition so the player renders it as
    // authored rather than with the default theme.
    const optionsMethod = entryClass.getStaticMethod(PRESO_OPTIONS_METHOD)
    const options = optionsMethod === undefined ? undefined : optionsMethod.invoke() as PresentationOptions
    return new PresoBundle(manifest, deck, options)
}

/**
 * Wraps the deck's options with an `onInitApp` that re-pins the asset root to
 * the `.preso` extraction dir after the app init resets it to CWD — so bundled
 * media resolves regardless of the player's working directory.
 */
export function presoRunOptions(bundle: PresoBundle, options: PresentationOptions | undefined): PresentationOptions {
    const result: PresentationOptions = options ?? {}
    const previous = result.onInitApp
    result.onInitApp = (app: ApplicationContext, control: ApplicationControl): void => {
        DataLoader.setAssetRoot(bundle.workDir)
        if (previous !== undefined) {
            previous(app, control)
        }
    }
    return result
}

/**
 * Turnkey: load a `.preso` and present it (CLI-only path; the interactive
 * player app drives [loadPresoFile] + DeckPlayer directly so it can host a
 * file picker in the same window).
 */
export function runPreso(path: string, options?: PresentationOptions): void {
    const bundle = loadPresoFile(path)
    RunPresentation(bundle.deck, presoRunOptions(bundle, options ?? bundle.options))
}
