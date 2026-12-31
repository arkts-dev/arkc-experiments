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

import { Assert, suite, test } from "@koalaui/harness"
import { ZipReader, ZipWriter } from "arktsx.compress"
import { DirectBuffer, ensureDirSync, existsSync, Process, readFileBinarySync, writeBinarySync, writeFileSync } from "arktsx.io"
import { OutI32 } from "arktsx.utils"
import { DataLoader } from "arktsx.ui"
import {
    DENSE_HUAWEI_THEME,
    loadPresoFile,
    PRESO_CONTRACT_VERSION,
    PRESO_ENTRY_METHOD,
    PRESO_FORMAT_VERSION,
    PresoManifest,
    resolveMediaPath,
    writePreso,
} from "../lib/index"

// The `.preso` container round-trips: writePreso emits a ZIP with the manifest,
// the deck bytecode and each asset entry; loadPresoFile reopens it and rejects
// a mismatched contract/format before it ever reaches the class loader. The
// reflective load is exercised against the demo .abc when it has been built.

function testDir(): string {
    const dir = `/tmp/preso-test-${Process.current().getPID().toString()}`
    ensureDirSync(dir)
    return dir
}

function decodeUtf8(data: DirectBuffer): string {
    const used = new OutI32()
    return data.decodeToString(0, data.length(), used)
}

function syntheticManifest(): PresoManifest {
    return {
        format: PRESO_FORMAT_VERSION,
        contract: PRESO_CONTRACT_VERSION,
        title: "synthetic",
        abc: "deck.abc",
        entryClass: "arktsx.preso.synthetic.main",
        entryMethod: PRESO_ENTRY_METHOD,
        assets: ["fonts/noto.ttf"],
    }
}

function manifestJson(manifest: PresoManifest): string {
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
    return JSON.stringifyJsonElement(root)
}

function zipWithManifest(manifestJson: string, outPath: string): void {
    const writer = ZipWriter.toMemory()
    writer.addText("preso.json", manifestJson)
    writer.addText("deck.abc", "not-real-bytecode")
    writer.finish()
    const out = writer.toBuffer()
    writeBinarySync(outPath, out, out.length())
    out.close()
}

export function main(): void {
    suite("preso container", () => {
        test("writePreso emits the manifest, deck bytecode and assets", () => {
            const dir = testDir()
            const abcPath = dir + "/demo.abc"
            writeFileSync(abcPath, "fake-bytecode")
            const assetDir = dir + "/assets"
            ensureDirSync(assetDir + "/fonts")
            writeFileSync(assetDir + "/fonts/noto.ttf", "font-bytes")
            const outPath = dir + "/talk.preso"
            writePreso(outPath, syntheticManifest(), abcPath, assetDir)

            const zipBuffer = readFileBinarySync(outPath)
            const reader = new ZipReader(zipBuffer)
            const names: string[] = []
            for (const entry of reader.entries()) {
                names.push(entry.name)
            }
            names.sort()
            Assert.equal(names.length, 3)
            Assert.equal(names[0], "deck.abc")
            Assert.equal(names[1], "fonts/noto.ttf")
            Assert.equal(names[2], "preso.json")

            const manifestBuffer = reader.extractByName("preso.json")
            Assert.isTrue(manifestBuffer !== undefined, "preso.json entry missing")
            const manifest = JSON.parseJsonElement(decodeUtf8(manifestBuffer!))
            Assert.equal(manifest.tryGetString("title", ""), "synthetic")
            Assert.equal(manifest.tryGetString("entryMethod", ""), PRESO_ENTRY_METHOD)
            Assert.equal(manifest.tryGetInteger("contract", 0), PRESO_CONTRACT_VERSION)
            manifestBuffer.close()

            // Stored asset bytes must survive the write — this guards the
            // buffer-lifetime contract of addStored (deferred copy at finish()).
            const assetBuffer = reader.extractByName("fonts/noto.ttf")
            Assert.isTrue(assetBuffer !== undefined, "fonts/noto.ttf entry missing")
            Assert.equal(decodeUtf8(assetBuffer!), "font-bytes")
            assetBuffer.close()
            zipBuffer.close()
        })

        test("loadPresoFile rejects a mismatched contract", () => {
            const bad = syntheticManifest()
            bad.contract = PRESO_CONTRACT_VERSION + 1
            const outPath = testDir() + "/bad-contract.preso"
            zipWithManifest(manifestJson(bad), outPath)
            try {
                loadPresoFile(outPath)
                Assert.fail("should have thrown for a mismatched contract")
            } catch (e) {
                Assert.isTrue(e.message.includes("contract"), e.message)
            }
        })

        test("loadPresoFile rejects old or missing contracts before loading bytecode", () => {
            const outPath = testDir() + "/old-contract.preso"
            for (const json of ['{"format":1,"contract":1}', '{"format":1}']) {
                zipWithManifest(json, outPath)
                try {
                    loadPresoFile(outPath)
                    Assert.fail("accepted a deck without a compatible ABI")
                } catch (e) {
                    Assert.isTrue(e.message.includes("contract"), e.message)
                }
            }
        })

        test("loadPresoFile rejects an unsupported format", () => {
            const bad = syntheticManifest()
            bad.format = PRESO_FORMAT_VERSION + 1
            const outPath = testDir() + "/bad-format.preso"
            zipWithManifest(manifestJson(bad), outPath)
            try {
                loadPresoFile(outPath)
                Assert.fail("should have thrown for an unsupported format")
            } catch (e) {
                Assert.isTrue(e.message.includes("format"), e.message)
            }
        })

        test("loadPresoFile loads the demo deck via reflection when built", () => {
            const demoAbc = ".arkts_tool/arkts_build_debug/linux/arktsx_preso_demo.abc"
            if (!existsSync(demoAbc)) {
                console.log("[preso.test] demo .abc not built — skipping reflective load test")
                return
            }
            const outPath = testDir() + "/demo.preso"
            const manifest: PresoManifest = {
                format: PRESO_FORMAT_VERSION,
                contract: PRESO_CONTRACT_VERSION,
                title: "arktsx.preso",
                abc: "deck.abc",
                entryClass: "arktsx.preso.demo.main",
                entryMethod: PRESO_ENTRY_METHOD,
            }
            writePreso(outPath, manifest, demoAbc)
            const bundle = loadPresoFile(outPath)
            Assert.equal(bundle.deck.slideCount, 21)
            Assert.equal(bundle.manifest.title, "arktsx.preso")
            // The deck's getPresentationOptions() round-trips so the player
            // renders it as authored (dense Huawei theme), not the default.
            Assert.isTrue(bundle.options !== undefined, "deck's getPresentationOptions was not reflected")
            Assert.equal(bundle.options!.theme, DENSE_HUAWEI_THEME)
        })
    })

    suite("preso media", () => {
        test("resolveMediaPath resolves relative paths against the asset root", () => {
            DataLoader.setAssetRoot("/tmp/preso-assets")
            Assert.equal(resolveMediaPath("bigbuckbunny.mp4"), "/tmp/preso-assets/bigbuckbunny.mp4")
            Assert.equal(resolveMediaPath("asset://cat.jpg"), "/tmp/preso-assets/cat.jpg")
            Assert.equal(resolveMediaPath("/abs/path.mp4"), "/abs/path.mp4")
            Assert.equal(resolveMediaPath("http://host/clip.mp4"), "http://host/clip.mp4")
        })
    })
}
