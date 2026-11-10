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

// get-models.mjs — Fetch the vendored ncnn model weights archive from the koala
// artifact repo and extract them into models/. Mirrors the download/versioning
// scheme of subprojects/ncnn/get_prebuilt.mjs.
//
//   node get-models.mjs            # full set (dev / app runtime)
//   node get-models.mjs --test     # CI subset (scrfd_10g only)
//   node get-models.mjs --version=1.0.0
//
// This replaces the per-file `curl` from raw.githubusercontent.com that
// vendor:models used to perform, so model weights come from a single pinned
// Nexus artifact (reproducible, no GitHub rate limits). The `test` variant is
// the minimal set CI loads, so CI does not pull the gaze/app-only weights.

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
            let key, val
            const eqIdx = arg.indexOf("=")
            if (eqIdx !== -1) {
                key = arg.slice(2, eqIdx)
                val = arg.slice(eqIdx + 1)
            } else {
                key = arg.slice(2)
                const next = argv[i + 1]
                if (next !== undefined && !next.startsWith("--")) {
                    val = next
                    i++
                } else {
                    val = true // bare flag (e.g. --test)
                }
            }
            args[key] = val
        }
    }
    return args
}

function getKoalaRepo() {
    return process.env.KOALA_REPO || "https://nexus.cn.bz-openlab.ru:10443/repository/arkui3-sdk/"
}

const args = parseArgs(process.argv.slice(2))
// 1.0.1 adds iris_landmark (the default gaze mode in arktsx/chat); 1.0.0 lacks it.
const version = args.version || "1.1.0"
const isTest = args.test !== undefined

const scriptDir = path.dirname(fileURLToPath(import.meta.url))
const outDir = path.join(scriptDir, "models")
const archiveBase = isTest ? `cv-models-test-${version}` : `cv-models-${version}`
const archiveName = `${archiveBase}.zip`
const url = `${getKoalaRepo()}cv-models/${version}/${archiveName}`

const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "cv-models-"))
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
    for (const item of fs.readdirSync(srcDir)) {
        fs.copyFileSync(path.join(srcDir, item), path.join(outDir, item))
    }
    console.log(`Models extracted to ${outDir}`)
} finally {
    fs.rmSync(tmpDir, { recursive: true, force: true })
}
