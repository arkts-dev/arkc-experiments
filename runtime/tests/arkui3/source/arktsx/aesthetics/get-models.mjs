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

// get-models.mjs — Fetch the SPbU parity-converted aesthetic model weights
// archive from the koala artifact repo and extract it into models/. Mirrors
// the download/versioning scheme of ../cv/get-models.mjs (a separate archive:
// the aesthetics weights are ~460 MB and cv consumers should not pull them).
//
//   node get-models.mjs                  # fetch aesthetics-models-1.0.0.zip
//   node get-models.mjs --version=1.0.0
//
// After extraction this also populates models/l2-ensemble/{Vendor}.{param,bin}
// (copies of the per-vendor weights) so AESTHETICS_L2_DIR=<pkg>/models/
// l2-ensemble works with no further setup. Weights are never committed.

import { spawnSync } from "child_process"
import fs from "fs"
import path from "path"
import os from "os"
import { fileURLToPath } from "url"

function parseArgs(argv) {
    const args = {}
    for (let i = 0; i < argv.length; i++) {
        const arg = argv[i]
        if (arg.startsWith("--")) {
            const eqIdx = arg.indexOf("=")
            if (eqIdx !== -1) {
                args[arg.slice(2, eqIdx)] = arg.slice(eqIdx + 1)
            } else {
                args[arg.slice(2)] = true
            }
        }
    }
    return args
}

function getKoalaRepo() {
    return process.env.KOALA_REPO || "https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk/"
}

const args = parseArgs(process.argv.slice(2))
// Keep in lockstep with upload-models.mjs: a default fetch must land on the
// version a default upload publishes.
const version = args.version || "1.0.0"

const scriptDir = path.dirname(fileURLToPath(import.meta.url))
const outDir = path.join(scriptDir, "models")
const archiveBase = `aesthetics-models-${version}`
const archiveName = `${archiveBase}.zip`
const url = `${getKoalaRepo()}aesthetics-models/${version}/${archiveName}`

const VENDORS = ["apple", "google", "huawei", "microsoft", "samsung"]
const VENDOR_CLASS = { apple: "Apple", google: "Google", huawei: "Huawei", microsoft: "Microsoft", samsung: "Samsung" }

const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "aesthetics-models-"))
try {
    const zipPath = path.join(tmpDir, archiveName)
    const extractDir = path.join(tmpDir, "extracted")

    console.log(`Downloading ${url}`)
    const curlResult = spawnSync(
        "curl",
        ["-fL", "--retry", "3", "--retry-delay", "5", "--progress-bar", "-o", zipPath, url],
        { stdio: "inherit" }
    )
    if (curlResult.status !== 0) {
        throw new Error(`curl failed with exit code ${curlResult.status}`)
    }

    console.log(`Extracting to ${extractDir}`)
    fs.mkdirSync(extractDir, { recursive: true })
    const unzipResult = spawnSync("unzip", ["-o", zipPath, "-d", extractDir], { stdio: "inherit" })
    if (unzipResult.status !== 0) {
        throw new Error(`unzip failed with exit code ${unzipResult.status}`)
    }

    fs.mkdirSync(outDir, { recursive: true })
    const srcDir = path.join(extractDir, archiveBase)
    if (!fs.existsSync(srcDir)) {
        throw new Error(`Expected top-level '${archiveBase}/' not found in archive`)
    }
    const copy = (from, to) => {
        fs.mkdirSync(path.dirname(to), { recursive: true })
        fs.copyFileSync(from, to)
    }
    // Remove stale vendor/yolo dirs first so re-vendoring cannot leave
    // duplicates at the wrong depth (the archive layout is flat per model).
    for (const name of fs.readdirSync(srcDir, { withFileTypes: true })) {
        if (!name.isDirectory() || name.name === "l2-ensemble") continue
        const target = path.join(outDir, name.name)
        if (fs.existsSync(target)) {
            fs.rmSync(target, { recursive: true, force: true })
        }
    }
    for (const entry of fs.readdirSync(srcDir, { withFileTypes: true })) {
        if (entry.name === "l2-ensemble" || entry.name === "SHA256SUMS" || entry.name === "catalog.json") {
            continue // regenerated below / informational
        }
        if (!entry.isDirectory()) {
            continue
        }
        // archive: resnet50-<v>/{model.param,model.bin,manifest.json} (flat) —
        // local layout nests them under the version dir.
        const dst = path.join(outDir, entry.name, version)
        fs.mkdirSync(dst, { recursive: true })
        for (const f of fs.readdirSync(path.join(srcDir, entry.name))) {
            fs.copyFileSync(path.join(srcDir, entry.name, f), path.join(dst, f))
        }
    }

    // Flat ensemble dir for AESTHETICS_L2_DIR (copies, not links: Windows-safe).
    const l2Dir = path.join(outDir, "l2-ensemble")
    fs.rmSync(l2Dir, { recursive: true, force: true })
    fs.mkdirSync(l2Dir, { recursive: true })
    for (const v of VENDORS) {
        const cls = VENDOR_CLASS[v]
        copy(path.join(srcDir, `resnet50-${v}`, "model.param"), path.join(l2Dir, `${cls}.param`))
        copy(path.join(srcDir, `resnet50-${v}`, "model.bin"), path.join(l2Dir, `${cls}.bin`))
    }

    // Verify the extracted weights against the archive's SHA256SUMS.
    const sumsPath = path.join(srcDir, "SHA256SUMS")
    if (fs.existsSync(sumsPath)) {
        const { createHash } = await import("crypto")
        const remap = (rel) => {
            // archive layout: ./resnet50-<v>/model.* and ./yolov8-ui21/model.*
            // local layout:  <name>/<version>/model.*
            const m = rel.trim().match(/^\.?\/?(resnet50-[a-z]+|yolov8-ui21)\/(.+)$/)
            return m ? path.join(outDir, m[1], version, m[2]) : null
        }
        let checked = 0
        for (const line of fs.readFileSync(sumsPath, "utf8").split("\n")) {
            const m = line.match(/^([0-9a-f]{64})\s+\*?(.+)$/)
            if (!m) continue
            const [, sha, rel] = m
            const local = remap(rel.trim())
            if (!local || !local.endsWith(".param") && !local.endsWith(".bin")) continue
            if (!fs.existsSync(local)) continue
            const h = createHash("sha256").update(fs.readFileSync(local)).digest("hex")
            if (h !== sha) {
                throw new Error(`checksum mismatch for ${rel}: expected ${sha}, got ${h}`)
            }
            checked++
        }
        console.log(`SHA256SUMS verified (${checked} weight files)`)
    }
    console.log(`Models extracted to ${outDir}`)
} finally {
    fs.rmSync(tmpDir, { recursive: true, force: true })
}
